/*
 * Hyper compositor bootstrap, derived from wlroots TinyWL 0.20.2.
 * TinyWL is released under CC0-1.0. This derivative is being modularized
 * before product-specific policy and shell IPC are added.
 */
#include "server.h"

static void finish_backend_states(struct wlr_backend_output_state *states,
		size_t states_len) {
	for (size_t i = 0; i < states_len; i++) {
		wlr_output_state_finish(&states[i].base);
	}
	free(states);
}

void output_management_publish(struct hyper_server *server) {
	session_lock_update(server);
	if (server->output_manager == NULL ||
			server->output_configuration_applying) {
		return;
	}

	struct wlr_output_configuration_v1 *config =
		wlr_output_configuration_v1_create();
	if (config == NULL) {
		wlr_log(WLR_ERROR, "failed to allocate current output configuration");
		return;
	}

	struct hyper_output *output;
	wl_list_for_each(output, &server->outputs, link) {
		struct wlr_output_configuration_head_v1 *head =
			wlr_output_configuration_head_v1_create(config,
				output->wlr_output);
		if (head == NULL) {
			wlr_log(WLR_ERROR, "failed to publish output %s",
				output->wlr_output->name);
			wlr_output_configuration_v1_destroy(config);
			return;
		}

		struct wlr_output_layout_output *layout_output =
			wlr_output_layout_get(server->output_layout, output->wlr_output);
		if (layout_output != NULL) {
			head->state.x = layout_output->x;
			head->state.y = layout_output->y;
		}
	}

	wlr_output_manager_v1_set_configuration(server->output_manager, config);
}

static bool test_output_configuration(struct hyper_server *server,
		struct wlr_output_configuration_v1 *config) {
	size_t states_len = 0;
	struct wlr_backend_output_state *states =
		wlr_output_configuration_v1_build_state(config, &states_len);
	if (states == NULL) {
		return false;
	}
	bool succeeded = wlr_backend_test(server->backend, states, states_len);
	finish_backend_states(states, states_len);
	return succeeded;
}

static bool apply_output_configuration(struct hyper_server *server,
		struct wlr_output_configuration_v1 *config) {
	size_t states_len = 0;
	struct wlr_backend_output_state *states =
		wlr_output_configuration_v1_build_state(config, &states_len);
	if (states == NULL) {
		return false;
	}

	server->output_configuration_applying = true;
	bool succeeded = wlr_backend_test(server->backend, states, states_len) &&
		wlr_backend_commit(server->backend, states, states_len);
	finish_backend_states(states, states_len);

	if (succeeded) {
		struct wlr_output_configuration_head_v1 *head;
		wl_list_for_each(head, &config->heads, link) {
			struct wlr_output_layout_output *layout_output =
				wlr_output_layout_get(server->output_layout,
					head->state.output);
			bool was_in_layout = layout_output != NULL;
			if (!head->state.enabled) {
				if (layout_output != NULL) {
					wlr_output_layout_remove(server->output_layout,
						head->state.output);
				}
				continue;
			}

			layout_output = wlr_output_layout_add(server->output_layout,
				head->state.output, head->state.x, head->state.y);
			if (layout_output == NULL) {
				wlr_log(WLR_ERROR, "failed to place output %s in layout",
					head->state.output->name);
				succeeded = false;
				break;
			}

			struct wlr_scene_output *scene_output =
				wlr_scene_get_scene_output(server->scene,
					head->state.output);
			if (!was_in_layout && scene_output != NULL) {
				wlr_scene_output_layout_add_output(server->scene_layout,
					layout_output, scene_output);
			}
		}
	}

	server->output_configuration_applying = false;
	configure_all_toplevels(server);
	output_management_publish(server);
	return succeeded;
}

static void output_manager_test(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, output_manager_test);
	struct wlr_output_configuration_v1 *config = data;
	if (test_output_configuration(server, config)) {
		wlr_output_configuration_v1_send_succeeded(config);
	} else {
		wlr_output_configuration_v1_send_failed(config);
	}
	wlr_output_configuration_v1_destroy(config);
}

static void output_manager_apply(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, output_manager_apply);
	struct wlr_output_configuration_v1 *config = data;
	if (apply_output_configuration(server, config)) {
		wlr_output_configuration_v1_send_succeeded(config);
	} else {
		wlr_output_configuration_v1_send_failed(config);
	}
	wlr_output_configuration_v1_destroy(config);
}

static void output_layout_change(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_server *server =
		wl_container_of(listener, server, output_layout_change);
	output_management_publish(server);
}

static void output_power_set_mode(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, output_power_set_mode);
	const struct wlr_output_power_v1_set_mode_event *event = data;
	bool enabled = event->mode == ZWLR_OUTPUT_POWER_V1_MODE_ON;

	struct wlr_output_state state;
	wlr_output_state_init(&state);
	wlr_output_state_set_enabled(&state, enabled);
	if (!wlr_output_commit_state(event->output, &state)) {
		wlr_log(WLR_ERROR, "failed to power %s output %s",
			enabled ? "on" : "off", event->output->name);
		wlr_output_state_finish(&state);
		return;
	}
	wlr_output_state_finish(&state);

	/* DPMS is temporary. Keep the output in the logical layout so clients can
	 * address it and request that it be powered on again. */
	configure_all_toplevels(server);
	output_management_publish(server);
	wlr_log(WLR_INFO, "powered %s output %s",
		enabled ? "on" : "off", event->output->name);
}

bool output_management_initialize(struct hyper_server *server) {
	server->output_manager =
		wlr_output_manager_v1_create(server->wl_display);
	server->output_power_manager =
		wlr_output_power_manager_v1_create(server->wl_display);
	if (server->output_manager == NULL || server->output_power_manager == NULL) {
		return false;
	}

	server->output_manager_apply.notify = output_manager_apply;
	wl_signal_add(&server->output_manager->events.apply,
		&server->output_manager_apply);
	server->output_manager_test.notify = output_manager_test;
	wl_signal_add(&server->output_manager->events.test,
		&server->output_manager_test);
	server->output_layout_change.notify = output_layout_change;
	wl_signal_add(&server->output_layout->events.change,
		&server->output_layout_change);
	server->output_power_set_mode.notify = output_power_set_mode;
	wl_signal_add(&server->output_power_manager->events.set_mode,
		&server->output_power_set_mode);
	output_management_publish(server);
	return true;
}

void output_management_finish(struct hyper_server *server) {
	wl_list_remove(&server->output_manager_apply.link);
	wl_list_remove(&server->output_manager_test.link);
	wl_list_remove(&server->output_layout_change.link);
	wl_list_remove(&server->output_power_set_mode.link);
}

static void output_frame(struct wl_listener *listener, void *data) {
	(void)data;
	/* This function is called every time an output is ready to display a frame,
	 * generally at the output's refresh rate (e.g. 60Hz). */
	struct hyper_output *output = wl_container_of(listener, output, frame);
	struct wlr_scene *scene = output->server->scene;

	struct wlr_scene_output *scene_output = wlr_scene_get_scene_output(
		scene, output->wlr_output);
	if (scene_output == NULL) {
		return;
	}

	/* Render the scene if needed and commit the output */
	wlr_scene_output_commit(scene_output, NULL);

	struct timespec now;
	clock_gettime(CLOCK_MONOTONIC, &now);
	wlr_scene_output_send_frame_done(scene_output, &now);
}

static void output_request_state(struct wl_listener *listener, void *data) {
	/* This function is called when the backend requests a new state for
	 * the output. For example, Wayland and X11 backends request a new mode
	 * when the output window is resized. */
	struct hyper_output *output = wl_container_of(listener, output, request_state);
	const struct wlr_output_event_request_state *event = data;
	if (wlr_output_commit_state(output->wlr_output, event->state)) {
		configure_all_toplevels(output->server);
		output_management_publish(output->server);
	}
}

static void output_destroy(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_output *output = wl_container_of(listener, output, destroy);

	wl_list_remove(&output->frame.link);
	wl_list_remove(&output->request_state.link);
	wl_list_remove(&output->destroy.link);
	wl_list_remove(&output->link);
	output_management_publish(output->server);
	free(output);
}

void server_new_output(struct wl_listener *listener, void *data) {
	/* This event is raised by the backend when a new output (aka a display or
	 * monitor) becomes available. */
	struct hyper_server *server =
		wl_container_of(listener, server, new_output);
	struct wlr_output *wlr_output = data;

	/* Configures the output created by the backend to use our allocator
	 * and our renderer. Must be done once, before committing the output */
	wlr_output_init_render(wlr_output, server->allocator, server->renderer);

	/* The output may be disabled, switch it on. */
	struct wlr_output_state state;
	wlr_output_state_init(&state);
	wlr_output_state_set_enabled(&state, true);

	/* Some backends don't have modes. DRM+KMS does, and we need to set a mode
	 * before we can use the output. The mode is a tuple of (width, height,
	 * refresh rate), and each monitor supports only a specific set of modes. We
	 * just pick the monitor's preferred mode, a more sophisticated compositor
	 * would let the user configure it. */
	struct wlr_output_mode *mode = wlr_output_preferred_mode(wlr_output);
	if (mode != NULL) {
		wlr_output_state_set_mode(&state, mode);
	}

	/* Atomically applies the new output state. */
	bool initially_enabled = wlr_output_commit_state(wlr_output, &state);
	wlr_output_state_finish(&state);
	if (!initially_enabled) {
		wlr_log(WLR_ERROR, "failed to enable output %s", wlr_output->name);
	}

	/* Allocates and configures our state for this output */
	struct hyper_output *output = calloc(1, sizeof(*output));
	output->wlr_output = wlr_output;
	output->server = server;

	/* Sets up a listener for the frame event. */
	output->frame.notify = output_frame;
	wl_signal_add(&wlr_output->events.frame, &output->frame);

	/* Sets up a listener for the state request event. */
	output->request_state.notify = output_request_state;
	wl_signal_add(&wlr_output->events.request_state, &output->request_state);

	/* Sets up a listener for the destroy event. */
	output->destroy.notify = output_destroy;
	wl_signal_add(&wlr_output->events.destroy, &output->destroy);

	wl_list_insert(&server->outputs, &output->link);

	/* Adds this to the output layout. The add_auto function arranges outputs
	 * from left-to-right in the order they appear. A more sophisticated
	 * compositor would let the user configure the arrangement of outputs in the
	 * layout.
	 *
	 * The output layout utility automatically adds a wl_output global to the
	 * display, which Wayland clients can see to find out information about the
	 * output (such as DPI, scale factor, manufacturer, etc).
	 */
	struct wlr_scene_output *scene_output = wlr_scene_output_create(server->scene, wlr_output);
	if (scene_output == NULL) {
		wlr_log(WLR_ERROR, "failed to create scene output for %s",
			wlr_output->name);
	} else if (initially_enabled) {
		struct wlr_output_layout_output *layout_output =
			wlr_output_layout_add_auto(server->output_layout, wlr_output);
		if (layout_output == NULL) {
			wlr_log(WLR_ERROR, "failed to add output %s to layout",
				wlr_output->name);
		} else {
			wlr_scene_output_layout_add_output(server->scene_layout,
				layout_output, scene_output);
		}
	}
	output_management_publish(server);
}
