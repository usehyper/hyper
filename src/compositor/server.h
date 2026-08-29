#pragma once

/*
 * Hyper compositor bootstrap, derived from wlroots TinyWL 0.20.2.
 * TinyWL is released under CC0-1.0. This derivative is being modularized
 * before product-specific policy and shell IPC are added.
 */
#include <assert.h>
#include <getopt.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/types.h>
#include <wayland-server-core.h>
#include <wlr/backend.h>
#include <wlr/render/allocator.h>
#include <wlr/render/wlr_renderer.h>
#include <wlr/types/wlr_cursor.h>
#include <wlr/types/wlr_compositor.h>
#include <wlr/types/wlr_data_device.h>
#include <wlr/types/wlr_data_control_v1.h>
#include <wlr/types/wlr_export_dmabuf_v1.h>
#include <wlr/types/wlr_ext_image_capture_source_v1.h>
#include <wlr/types/wlr_ext_image_copy_capture_v1.h>
#include <wlr/types/wlr_fractional_scale_v1.h>
#include <wlr/types/wlr_idle_inhibit_v1.h>
#include <wlr/types/wlr_idle_notify_v1.h>
#include <wlr/types/wlr_input_device.h>
#include <wlr/types/wlr_input_method_v2.h>
#include <wlr/types/wlr_keyboard.h>
#include <wlr/types/wlr_keyboard_shortcuts_inhibit_v1.h>
#include <wlr/types/wlr_output.h>
#include <wlr/types/wlr_output_layout.h>
#include <wlr/types/wlr_output_management_v1.h>
#include <wlr/types/wlr_output_power_management_v1.h>
#include <wlr/types/wlr_pointer.h>
#include <wlr/types/wlr_pointer_constraints_v1.h>
#include <wlr/types/wlr_pointer_gestures_v1.h>
#include <wlr/types/wlr_presentation_time.h>
#include <wlr/types/wlr_primary_selection_v1.h>
#include <wlr/types/wlr_relative_pointer_v1.h>
#include <wlr/types/wlr_scene.h>
#include <wlr/types/wlr_seat.h>
#include <wlr/types/wlr_session_lock_v1.h>
#include <wlr/types/wlr_single_pixel_buffer_v1.h>
#include <wlr/types/wlr_subcompositor.h>
#include <wlr/types/wlr_text_input_v3.h>
#include <wlr/types/wlr_touch.h>
#include <wlr/types/wlr_viewporter.h>
#include <wlr/types/wlr_xcursor_manager.h>
#include <wlr/types/wlr_xdg_output_v1.h>
#include <wlr/types/wlr_xdg_shell.h>
#include <wlr/types/wlr_xdg_decoration_v1.h>
#include <wlr/types/wlr_xdg_activation_v1.h>
#include <wlr/util/log.h>
#include <wlr/xwayland.h>
#include <xkbcommon/xkbcommon.h>

/* For brevity's sake, struct members are annotated where they are used. */
enum hyper_cursor_mode {
	TINYWL_CURSOR_PASSTHROUGH,
	TINYWL_CURSOR_MOVE,
	TINYWL_CURSOR_RESIZE,
};

struct hyper_server {
	struct wl_display *wl_display;
	struct wlr_backend *backend;
	struct wlr_renderer *renderer;
	struct wlr_allocator *allocator;
	struct wlr_compositor *compositor;
	struct wlr_scene *scene;
	struct wlr_scene_output_layout *scene_layout;
	struct wlr_session_lock_manager_v1 *session_lock_manager;
	struct wlr_session_lock_v1 *session_lock;
	struct wlr_scene_tree *session_lock_tree;
	struct wlr_scene_rect *session_lock_background;
	struct wl_list session_lock_surfaces;
	struct wl_listener new_session_lock;
	struct wl_listener session_lock_new_surface;
	struct wl_listener session_lock_unlock;
	struct wl_listener session_lock_destroy;
	bool session_locked;
	struct wlr_screencopy_manager_v1 *screencopy_manager;
	struct wlr_export_dmabuf_manager_v1 *export_dmabuf_manager;
	struct wlr_ext_output_image_capture_source_manager_v1 *output_capture_manager;
	struct wlr_ext_image_copy_capture_manager_v1 *image_copy_capture_manager;
	struct wlr_xdg_output_manager_v1 *xdg_output_manager;
	struct wlr_xdg_activation_v1 *xdg_activation;
	struct wl_listener xdg_activation_new_token;
	struct wl_listener xdg_activation_request;
	struct wlr_single_pixel_buffer_manager_v1 *single_pixel_buffer_manager;
	struct wlr_relative_pointer_manager_v1 *relative_pointer_manager;
	struct wlr_pointer_constraints_v1 *pointer_constraints;
	struct wlr_pointer_gestures_v1 *pointer_gestures;
	struct wlr_pointer_constraint_v1 *active_pointer_constraint;
	struct wl_listener new_pointer_constraint;
	struct wl_listener pointer_constraint_commit;
	struct wlr_idle_notifier_v1 *idle_notifier;
	struct wlr_idle_inhibit_manager_v1 *idle_inhibit_manager;
	struct wl_listener new_idle_inhibitor;
	struct wlr_text_input_manager_v3 *text_input_manager;
	struct wlr_input_method_manager_v2 *input_method_manager;
	struct hyper_input_relay *input_relay;
	struct wlr_keyboard_shortcuts_inhibit_manager_v1 *shortcuts_inhibit_manager;
	struct wl_listener new_shortcuts_inhibitor;

	struct wlr_xdg_shell *xdg_shell;
	struct wl_listener new_xdg_toplevel;
	struct wl_listener new_xdg_popup;
	struct wl_list toplevels;
	struct wlr_xwayland *xwayland;
	struct wl_listener xwayland_ready;
	struct wl_listener new_xwayland_surface;
	struct wl_list xwayland_surfaces;
	struct wlr_xdg_decoration_manager_v1 *decoration_manager;
	struct wl_listener new_toplevel_decoration;

	struct wlr_cursor *cursor;
	struct wlr_xcursor_manager *cursor_mgr;
	struct wl_listener cursor_motion;
	struct wl_listener cursor_motion_absolute;
	struct wl_listener cursor_button;
	struct wl_listener cursor_axis;
	struct wl_listener cursor_frame;
	struct wl_listener cursor_swipe_begin;
	struct wl_listener cursor_swipe_update;
	struct wl_listener cursor_swipe_end;
	struct wl_listener cursor_pinch_begin;
	struct wl_listener cursor_pinch_update;
	struct wl_listener cursor_pinch_end;
	struct wl_listener cursor_hold_begin;
	struct wl_listener cursor_hold_end;
	struct wl_listener cursor_touch_down;
	struct wl_listener cursor_touch_up;
	struct wl_listener cursor_touch_motion;
	struct wl_listener cursor_touch_cancel;
	struct wl_listener cursor_touch_frame;

	struct wlr_seat *seat;
	struct wlr_scene_tree *drag_icon_tree;
	struct wl_listener request_start_drag;
	struct wl_listener start_drag;
	struct wl_listener drag_destroy;
	bool drag_active;
	struct wl_listener new_input;
	struct wl_listener request_cursor;
	struct wl_listener pointer_focus_change;
	struct wl_listener request_set_selection;
	struct wl_list keyboards;
	struct wl_list touches;
	size_t touch_device_count;
	enum hyper_cursor_mode cursor_mode;
	struct hyper_toplevel *grabbed_toplevel;
	double grab_x, grab_y;
	struct wlr_box grab_geobox;
	uint32_t resize_edges;

	struct wlr_output_layout *output_layout;
	struct wlr_output_manager_v1 *output_manager;
	struct wlr_output_power_manager_v1 *output_power_manager;
	struct wl_list outputs;
	struct wl_listener new_output;
	struct wl_listener output_layout_change;
	struct wl_listener output_manager_apply;
	struct wl_listener output_manager_test;
	struct wl_listener output_power_set_mode;
	bool output_configuration_applying;

	int ipc_server_fd;
	int ipc_client_fd;
	bool ipc_owns_socket;
	struct wl_event_source *ipc_server_source;
	struct wl_event_source *ipc_client_source;
	pid_t shell_pid;
	struct wl_event_source *shell_exit_source;
	bool shell_failed;
	char ipc_buffer[4096];
	size_t ipc_buffer_size;
	uint64_t next_surface_id;
};

struct hyper_output {
	struct wl_list link;
	struct hyper_server *server;
	struct wlr_output *wlr_output;
	struct wl_listener frame;
	struct wl_listener request_state;
	struct wl_listener destroy;
};

struct hyper_toplevel {
	struct wl_list link;
	struct hyper_server *server;
	struct wlr_xdg_toplevel *xdg_toplevel;
	struct wlr_scene_tree *scene_tree;
	struct wlr_xdg_toplevel_decoration_v1 *decoration;
	struct hyper_decoration *decoration_state;
	bool is_shell;
	pid_t pid;
	char application_id[33];
	uint64_t surface_id;
	struct wl_listener map;
	struct wl_listener unmap;
	struct wl_listener commit;
	struct wl_listener destroy;
	struct wl_listener request_move;
	struct wl_listener request_resize;
	struct wl_listener request_maximize;
	struct wl_listener request_fullscreen;
	struct wl_listener set_app_id;
	struct wl_listener set_title;
};

struct hyper_popup {
	struct wlr_xdg_popup *xdg_popup;
	struct wl_listener commit;
	struct wl_listener destroy;
};

struct hyper_decoration {
	struct wlr_xdg_toplevel_decoration_v1 *decoration;
	struct hyper_toplevel *toplevel;
	struct wl_listener request_mode;
	struct wl_listener destroy;
};

struct hyper_keyboard {
	struct wl_list link;
	struct hyper_server *server;
	struct wlr_keyboard *wlr_keyboard;

	struct wl_listener modifiers;
	struct wl_listener key;
	struct wl_listener destroy;
};

struct hyper_touch {
	struct wl_list link;
	struct hyper_server *server;
	struct wlr_input_device *device;
	struct wl_listener destroy;
};


void focus_toplevel(struct hyper_toplevel *toplevel);
void reset_cursor_mode(struct hyper_server *server);
void server_new_input(struct wl_listener *listener, void *data);
void seat_request_cursor(struct wl_listener *listener, void *data);
void seat_pointer_focus_change(struct wl_listener *listener, void *data);
void seat_request_set_selection(struct wl_listener *listener, void *data);
bool dnd_initialize(struct hyper_server *server);
void dnd_finish(struct hyper_server *server);
void dnd_update_position(struct hyper_server *server, double lx, double ly);
void dnd_cancel(struct hyper_server *server);
void server_cursor_motion(struct wl_listener *listener, void *data);
void server_cursor_motion_absolute(struct wl_listener *listener, void *data);
void server_cursor_button(struct wl_listener *listener, void *data);
void server_cursor_axis(struct wl_listener *listener, void *data);
void server_cursor_frame(struct wl_listener *listener, void *data);
void server_cursor_swipe_begin(struct wl_listener *listener, void *data);
void server_cursor_swipe_update(struct wl_listener *listener, void *data);
void server_cursor_swipe_end(struct wl_listener *listener, void *data);
void server_cursor_pinch_begin(struct wl_listener *listener, void *data);
void server_cursor_pinch_update(struct wl_listener *listener, void *data);
void server_cursor_pinch_end(struct wl_listener *listener, void *data);
void server_cursor_hold_begin(struct wl_listener *listener, void *data);
void server_cursor_hold_end(struct wl_listener *listener, void *data);
void server_cursor_touch_down(struct wl_listener *listener, void *data);
void server_cursor_touch_up(struct wl_listener *listener, void *data);
void server_cursor_touch_motion(struct wl_listener *listener, void *data);
void server_cursor_touch_cancel(struct wl_listener *listener, void *data);
void server_cursor_touch_frame(struct wl_listener *listener, void *data);
void server_new_output(struct wl_listener *listener, void *data);
bool output_management_initialize(struct hyper_server *server);
void output_management_finish(struct hyper_server *server);
void output_management_publish(struct hyper_server *server);
bool session_lock_initialize(struct hyper_server *server);
void session_lock_finish(struct hyper_server *server);
void session_lock_update(struct hyper_server *server);
void session_lock_raise(struct hyper_server *server);
void server_new_xdg_toplevel(struct wl_listener *listener, void *data);
void server_new_xdg_popup(struct wl_listener *listener, void *data);
void configure_all_toplevels(struct hyper_server *server);
bool xwayland_initialize(struct hyper_server *server);
void xwayland_finish(struct hyper_server *server);
void xwayland_configure_all(struct hyper_server *server);
void focus_xwayland_surface(struct hyper_server *server,
	struct wlr_xwayland_surface *xsurface);
void server_new_toplevel_decoration(struct wl_listener *listener, void *data);
bool ipc_initialize(struct hyper_server *server);
void ipc_finish(struct hyper_server *server);
void ipc_surface_added(struct hyper_toplevel *toplevel);
void ipc_surface_removed(struct hyper_toplevel *toplevel);
void ipc_surface_focused(struct hyper_toplevel *toplevel);
void ipc_surface_updated(struct hyper_toplevel *toplevel);
void ipc_launch_requested(struct hyper_server *server, const char *application_id);
bool protocols_initialize(struct hyper_server *server);
void protocols_finish(struct hyper_server *server);
void protocols_notify_activity(struct hyper_server *server);
void protocols_update_shortcuts_inhibition(struct hyper_server *server);
bool protocols_shortcuts_inhibited(struct hyper_server *server);
void protocols_update_pointer_constraint(struct hyper_server *server,
	struct wlr_surface *surface);
void protocols_cursor_move_relative(struct hyper_server *server,
	struct wlr_input_device *device, double delta_x, double delta_y);
void protocols_cursor_move_absolute(struct hyper_server *server,
	struct wlr_input_device *device, double x, double y);
bool text_input_initialize(struct hyper_server *server);
void text_input_finish(struct hyper_server *server);
void text_input_set_focus(struct hyper_server *server,
	struct wlr_surface *surface);
struct wlr_input_method_keyboard_grab_v2 *text_input_keyboard_grab(
	struct hyper_server *server);
