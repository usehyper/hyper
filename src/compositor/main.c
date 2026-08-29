/*
 * Hyper compositor bootstrap, derived from wlroots TinyWL 0.20.2.
 * TinyWL is released under CC0-1.0. This derivative is being modularized
 * before product-specific policy and shell IPC are added.
 */
#include "server.h"

#include <signal.h>
#include <sys/wait.h>

static int shell_process_exited(int signal_number, void *data) {
	(void)signal_number;
	struct hyper_server *server = data;
	int status = 0;
	const pid_t result = waitpid(server->shell_pid, &status, WNOHANG);
	if (result != server->shell_pid) {
		return 0;
	}
	server->shell_pid = -1;
	server->shell_failed = true;
	if (WIFEXITED(status)) {
		wlr_log(WLR_ERROR, "Hyper shell client exited with status %d",
			WEXITSTATUS(status));
	} else if (WIFSIGNALED(status)) {
		wlr_log(WLR_ERROR, "Hyper shell client terminated by signal %d",
			WTERMSIG(status));
	} else {
		wlr_log(WLR_ERROR, "Hyper shell client exited unexpectedly");
	}
	wl_display_terminate(server->wl_display);
	return 0;
}

int main(int argc, char *argv[]) {
	wlr_log_init(WLR_DEBUG, NULL);
	char *startup_cmd = NULL;
	char *shell_client = NULL;
	const char *socket_name = "wayland-hyper-next";

	int c;
	while ((c = getopt(argc, argv, "c:s:S:h")) != -1) {
		switch (c) {
		case 'c':
			shell_client = optarg;
			break;
		case 's':
			startup_cmd = optarg;
			break;
		case 'S':
			socket_name = optarg;
			break;
		default:
			printf("Usage: %s [-S socket] [-c shell client] [-s startup command]\n", argv[0]);
			return 0;
		}
	}
	if (optind < argc) {
		printf("Usage: %s [-S socket] [-c shell client] [-s startup command]\n", argv[0]);
		return 0;
	}

	struct hyper_server server = {0};
	/* The Wayland display is managed by libwayland. It handles accepting
	 * clients from the Unix socket, managing Wayland globals, and so on. */
	server.wl_display = wl_display_create();
	if (!ipc_initialize(&server)) {
		wlr_log(WLR_ERROR, "failed to initialize Hyper compositor IPC");
		wl_display_destroy(server.wl_display);
		return 1;
	}
	/* The backend is a wlroots feature which abstracts the underlying input and
	 * output hardware. The autocreate option will choose the most suitable
	 * backend based on the current environment, such as opening an X11 window
	 * if an X11 server is running. */
	server.backend = wlr_backend_autocreate(wl_display_get_event_loop(server.wl_display), NULL);
	if (server.backend == NULL) {
		wlr_log(WLR_ERROR, "failed to create wlr_backend");
		return 1;
	}

	/* Autocreates a renderer, either Pixman, GLES2 or Vulkan for us. The user
	 * can also specify a renderer using the WLR_RENDERER env var.
	 * The renderer is responsible for defining the various pixel formats it
	 * supports for shared memory, this configures that for clients. */
	server.renderer = wlr_renderer_autocreate(server.backend);
	if (server.renderer == NULL) {
		wlr_log(WLR_ERROR, "failed to create wlr_renderer");
		return 1;
	}

	wlr_renderer_init_wl_display(server.renderer, server.wl_display);

	/* Autocreates an allocator for us.
	 * The allocator is the bridge between the renderer and the backend. It
	 * handles the buffer creation, allowing wlroots to render onto the
	 * screen */
	server.allocator = wlr_allocator_autocreate(server.backend,
		server.renderer);
	if (server.allocator == NULL) {
		wlr_log(WLR_ERROR, "failed to create wlr_allocator");
		return 1;
	}

	/* This creates some hands-off wlroots interfaces. The compositor is
	 * necessary for clients to allocate surfaces, the subcompositor allows to
	 * assign the role of subsurfaces to surfaces and the data device manager
	 * handles the clipboard. Each of these wlroots interfaces has room for you
	 * to dig your fingers in and play with their behavior if you want. Note that
	 * the clients cannot set the selection directly without compositor approval,
	 * see the handling of the request_set_selection event below.*/
	server.compositor =
		wlr_compositor_create(server.wl_display, 5, server.renderer);
	wlr_subcompositor_create(server.wl_display);
	wlr_data_device_manager_create(server.wl_display);
	wlr_primary_selection_v1_device_manager_create(server.wl_display);
	wlr_data_control_manager_v1_create(server.wl_display);
	wlr_viewporter_create(server.wl_display);
	wlr_fractional_scale_manager_v1_create(server.wl_display, 1);
	wlr_presentation_create(server.wl_display, server.backend, 2);
	/* Creates an output layout, which a wlroots utility for working with an
	 * arrangement of screens in a physical layout. */
	server.output_layout = wlr_output_layout_create(server.wl_display);
	if (!protocols_initialize(&server)) {
		wlr_log(WLR_ERROR, "failed to initialize workstation protocols");
		wlr_allocator_destroy(server.allocator);
		wlr_renderer_destroy(server.renderer);
		wlr_backend_destroy(server.backend);
		ipc_finish(&server);
		wl_display_destroy(server.wl_display);
		return 1;
	}

	/* Configure a listener to be notified when new outputs are available on the
	 * backend. */
	wl_list_init(&server.outputs);
	if (!output_management_initialize(&server)) {
		wlr_log(WLR_ERROR, "failed to initialize output management");
		return 1;
	}
	server.new_output.notify = server_new_output;
	wl_signal_add(&server.backend->events.new_output, &server.new_output);

	/* Create a scene graph. This is a wlroots abstraction that handles all
	 * rendering and damage tracking. All the compositor author needs to do
	 * is add things that should be rendered to the scene graph at the proper
	 * positions and then call wlr_scene_output_commit() to render a frame if
	 * necessary.
	 */
	server.scene = wlr_scene_create();
	server.scene_layout = wlr_scene_attach_output_layout(server.scene, server.output_layout);
	if (!session_lock_initialize(&server)) {
		wlr_log(WLR_ERROR, "failed to initialize secure session locking");
		return 1;
	}

	/* Set up xdg-shell version 3. The xdg-shell is a Wayland protocol which is
	 * used for application windows. For more detail on shells, refer to
	 * https://drewdevault.com/2018/07/29/Wayland-shells.html.
	 */
	wl_list_init(&server.toplevels);
	server.xdg_shell = wlr_xdg_shell_create(server.wl_display, 3);
	server.new_xdg_toplevel.notify = server_new_xdg_toplevel;
	wl_signal_add(&server.xdg_shell->events.new_toplevel, &server.new_xdg_toplevel);
	server.new_xdg_popup.notify = server_new_xdg_popup;
	wl_signal_add(&server.xdg_shell->events.new_popup, &server.new_xdg_popup);
	server.decoration_manager =
		wlr_xdg_decoration_manager_v1_create(server.wl_display);
	server.new_toplevel_decoration.notify = server_new_toplevel_decoration;
	wl_signal_add(&server.decoration_manager->events.new_toplevel_decoration,
		&server.new_toplevel_decoration);

	/*
	 * Creates a cursor, which is a wlroots utility for tracking the cursor
	 * image shown on screen.
	 */
	server.cursor = wlr_cursor_create();
	wlr_cursor_attach_output_layout(server.cursor, server.output_layout);

	/* Creates an xcursor manager, another wlroots utility which loads up
	 * Xcursor themes to source cursor images from and makes sure that cursor
	 * images are available at all scale factors on the screen (necessary for
	 * HiDPI support). */
	server.cursor_mgr = wlr_xcursor_manager_create(NULL, 24);

	/*
	 * wlr_cursor *only* displays an image on screen. It does not move around
	 * when the pointer moves. However, we can attach input devices to it, and
	 * it will generate aggregate events for all of them. In these events, we
	 * can choose how we want to process them, forwarding them to clients and
	 * moving the cursor around. More detail on this process is described in
	 * https://drewdevault.com/2018/07/17/Input-handling-in-wlroots.html.
	 *
	 * And more comments are sprinkled throughout the notify functions above.
	 */
	server.cursor_mode = TINYWL_CURSOR_PASSTHROUGH;
	server.cursor_motion.notify = server_cursor_motion;
	wl_signal_add(&server.cursor->events.motion, &server.cursor_motion);
	server.cursor_motion_absolute.notify = server_cursor_motion_absolute;
	wl_signal_add(&server.cursor->events.motion_absolute,
			&server.cursor_motion_absolute);
	server.cursor_button.notify = server_cursor_button;
	wl_signal_add(&server.cursor->events.button, &server.cursor_button);
	server.cursor_axis.notify = server_cursor_axis;
	wl_signal_add(&server.cursor->events.axis, &server.cursor_axis);
	server.cursor_frame.notify = server_cursor_frame;
	wl_signal_add(&server.cursor->events.frame, &server.cursor_frame);
	server.cursor_swipe_begin.notify = server_cursor_swipe_begin;
	wl_signal_add(&server.cursor->events.swipe_begin, &server.cursor_swipe_begin);
	server.cursor_swipe_update.notify = server_cursor_swipe_update;
	wl_signal_add(&server.cursor->events.swipe_update, &server.cursor_swipe_update);
	server.cursor_swipe_end.notify = server_cursor_swipe_end;
	wl_signal_add(&server.cursor->events.swipe_end, &server.cursor_swipe_end);
	server.cursor_pinch_begin.notify = server_cursor_pinch_begin;
	wl_signal_add(&server.cursor->events.pinch_begin, &server.cursor_pinch_begin);
	server.cursor_pinch_update.notify = server_cursor_pinch_update;
	wl_signal_add(&server.cursor->events.pinch_update, &server.cursor_pinch_update);
	server.cursor_pinch_end.notify = server_cursor_pinch_end;
	wl_signal_add(&server.cursor->events.pinch_end, &server.cursor_pinch_end);
	server.cursor_hold_begin.notify = server_cursor_hold_begin;
	wl_signal_add(&server.cursor->events.hold_begin, &server.cursor_hold_begin);
	server.cursor_hold_end.notify = server_cursor_hold_end;
	wl_signal_add(&server.cursor->events.hold_end, &server.cursor_hold_end);
	server.cursor_touch_down.notify = server_cursor_touch_down;
	wl_signal_add(&server.cursor->events.touch_down, &server.cursor_touch_down);
	server.cursor_touch_up.notify = server_cursor_touch_up;
	wl_signal_add(&server.cursor->events.touch_up, &server.cursor_touch_up);
	server.cursor_touch_motion.notify = server_cursor_touch_motion;
	wl_signal_add(&server.cursor->events.touch_motion, &server.cursor_touch_motion);
	server.cursor_touch_cancel.notify = server_cursor_touch_cancel;
	wl_signal_add(&server.cursor->events.touch_cancel, &server.cursor_touch_cancel);
	server.cursor_touch_frame.notify = server_cursor_touch_frame;
	wl_signal_add(&server.cursor->events.touch_frame, &server.cursor_touch_frame);

	/*
	 * Configures a seat, which is a single "seat" at which a user sits and
	 * operates the computer. This conceptually includes up to one keyboard,
	 * pointer, touch, and drawing tablet device. We also rig up a listener to
	 * let us know when new input devices are available on the backend.
	 */
	wl_list_init(&server.keyboards);
	wl_list_init(&server.touches);
	server.new_input.notify = server_new_input;
	wl_signal_add(&server.backend->events.new_input, &server.new_input);
	server.seat = wlr_seat_create(server.wl_display, "seat0");
	if (!dnd_initialize(&server)) {
		wlr_log(WLR_ERROR, "failed to initialize drag-and-drop");
		return 1;
	}
	if (!xwayland_initialize(&server)) {
		wlr_log(WLR_ERROR, "failed to initialize XWayland compatibility");
		return 1;
	}
	server.request_cursor.notify = seat_request_cursor;
	wl_signal_add(&server.seat->events.request_set_cursor,
			&server.request_cursor);
	server.pointer_focus_change.notify = seat_pointer_focus_change;
	wl_signal_add(&server.seat->pointer_state.events.focus_change,
			&server.pointer_focus_change);
	server.request_set_selection.notify = seat_request_set_selection;
	wl_signal_add(&server.seat->events.request_set_selection,
			&server.request_set_selection);
	if (!text_input_initialize(&server)) {
		wlr_log(WLR_ERROR, "failed to initialize text-input relay");
		return 1;
	}

	/* Add a Unix socket to the Wayland display. */
	if (wl_display_add_socket(server.wl_display, socket_name) != 0) {
		wlr_log(WLR_ERROR, "failed to create Wayland socket %s", socket_name);
		wlr_backend_destroy(server.backend);
		return 1;
	}

	/* Start the backend. This will enumerate outputs and inputs, become the DRM
	 * master, etc */
	if (!wlr_backend_start(server.backend)) {
		wlr_backend_destroy(server.backend);
		wl_display_destroy(server.wl_display);
		return 1;
	}

	/* Set the WAYLAND_DISPLAY environment variable to our socket and run the
	 * startup command if requested. */
	setenv("WAYLAND_DISPLAY", socket_name, true);
	if (shell_client != NULL) {
		server.shell_pid = fork();
		if (server.shell_pid == 0) {
			setenv("QT_QPA_PLATFORM", "wayland", true);
			execl(shell_client, shell_client, "--client", (void *)NULL);
			_exit(127);
		}
		if (server.shell_pid < 0) {
			wlr_log(WLR_ERROR, "failed to launch Hyper shell client");
			server.shell_failed = true;
			wl_display_terminate(server.wl_display);
		} else {
			server.shell_exit_source = wl_event_loop_add_signal(
				wl_display_get_event_loop(server.wl_display), SIGCHLD,
				shell_process_exited, &server);
			if (server.shell_exit_source == NULL) {
				wlr_log(WLR_ERROR,
					"failed to supervise Hyper shell client");
				kill(server.shell_pid, SIGTERM);
				server.shell_failed = true;
				wl_display_terminate(server.wl_display);
			}
		}
	}
	if (startup_cmd) {
		if (fork() == 0) {
			execl("/bin/sh", "/bin/sh", "-c", startup_cmd, (void *)NULL);
		}
	}
	/* Run the Wayland event loop. This does not return until you exit the
	 * compositor. Starting the backend rigged up all of the necessary event
	 * loop configuration to listen to libinput events, DRM events, generate
	 * frame events at the refresh rate, and so on. */
	wlr_log(WLR_INFO, "Hyper compositor is running on WAYLAND_DISPLAY=%s",
			socket_name);
	wl_display_run(server.wl_display);
	if (server.shell_exit_source != NULL) {
		wl_event_source_remove(server.shell_exit_source);
		server.shell_exit_source = NULL;
	}


	/* Once wl_display_run returns, we destroy all clients then shut down the
	 * server. */
	xwayland_finish(&server);
	wl_display_destroy_clients(server.wl_display);

	wl_list_remove(&server.new_xdg_toplevel.link);
	wl_list_remove(&server.new_xdg_popup.link);
	wl_list_remove(&server.new_toplevel_decoration.link);

	wl_list_remove(&server.cursor_motion.link);
	wl_list_remove(&server.cursor_motion_absolute.link);
	wl_list_remove(&server.cursor_button.link);
	wl_list_remove(&server.cursor_axis.link);
	wl_list_remove(&server.cursor_frame.link);
	wl_list_remove(&server.cursor_swipe_begin.link);
	wl_list_remove(&server.cursor_swipe_update.link);
	wl_list_remove(&server.cursor_swipe_end.link);
	wl_list_remove(&server.cursor_pinch_begin.link);
	wl_list_remove(&server.cursor_pinch_update.link);
	wl_list_remove(&server.cursor_pinch_end.link);
	wl_list_remove(&server.cursor_hold_begin.link);
	wl_list_remove(&server.cursor_hold_end.link);
	wl_list_remove(&server.cursor_touch_down.link);
	wl_list_remove(&server.cursor_touch_up.link);
	wl_list_remove(&server.cursor_touch_motion.link);
	wl_list_remove(&server.cursor_touch_cancel.link);
	wl_list_remove(&server.cursor_touch_frame.link);

	wl_list_remove(&server.new_input.link);
	wl_list_remove(&server.request_cursor.link);
	wl_list_remove(&server.pointer_focus_change.link);
	wl_list_remove(&server.request_set_selection.link);

	wl_list_remove(&server.new_output.link);
	output_management_finish(&server);

	text_input_finish(&server);
	dnd_finish(&server);
	session_lock_finish(&server);
	wlr_scene_node_destroy(&server.scene->tree.node);
	wlr_xcursor_manager_destroy(server.cursor_mgr);
	wlr_cursor_destroy(server.cursor);
	wlr_allocator_destroy(server.allocator);
	wlr_renderer_destroy(server.renderer);
	protocols_finish(&server);
	wlr_backend_destroy(server.backend);
	ipc_finish(&server);
	wl_display_destroy(server.wl_display);
	return server.shell_failed ? 1 : 0;
}
