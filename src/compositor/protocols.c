#include "server.h"

#include <wlr/types/wlr_screencopy_v1.h>
#include <wlr/util/region.h>

struct hyper_pointer_constraint {
	struct hyper_server *server;
	struct wlr_pointer_constraint_v1 *constraint;
	struct wl_listener set_region;
	struct wl_listener destroy;
};

struct hyper_idle_inhibitor {
	struct hyper_server *server;
	struct wlr_idle_inhibitor_v1 *inhibitor;
	struct wl_listener map;
	struct wl_listener unmap;
	struct wl_listener destroy;
};

struct hyper_activation_token {
	bool authorized;
	struct wl_listener destroy;
};

static void activation_token_destroyed(
		struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_activation_token *token =
		wl_container_of(listener, token, destroy);
	wl_list_remove(&token->destroy.link);
	free(token);
}

static void activation_new_token(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, xdg_activation_new_token);
	struct wlr_xdg_activation_token_v1 *wlr_token = data;
	struct hyper_activation_token *token = calloc(1, sizeof(*token));
	if (token == NULL) {
		wlr_log(WLR_ERROR, "failed to track XDG activation token");
		return;
	}
	/* wlroots has already validated that the serial belongs to this client and
	 * that the supplied source surface had input focus. Hyper additionally
	 * requires both values so background clients cannot mint focus tokens. */
	token->authorized = wlr_token->seat == server->seat &&
		wlr_token->surface != NULL;
	token->destroy.notify = activation_token_destroyed;
	wl_signal_add(&wlr_token->events.destroy, &token->destroy);
	wlr_token->data = token;
}

static void activation_request(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, xdg_activation_request);
	const struct wlr_xdg_activation_v1_request_activate_event *event = data;
	struct hyper_activation_token *token = event->token->data;
	struct wlr_xdg_toplevel *xdg_toplevel =
		wlr_xdg_toplevel_try_from_wlr_surface(event->surface);
	if (server->session_locked || token == NULL || !token->authorized ||
			xdg_toplevel == NULL || !event->surface->mapped ||
			event->surface->data == NULL) {
		wlr_log(WLR_ERROR, "rejected XDG activation request");
		return;
	}
	struct hyper_toplevel *toplevel = event->surface->data;
	if (toplevel->xdg_toplevel != xdg_toplevel) {
		wlr_log(WLR_ERROR, "rejected XDG activation for unknown surface");
		return;
	}
	focus_toplevel(toplevel);
	wlr_log(WLR_INFO, "accepted XDG activation for %s",
		toplevel->application_id[0] == '\0' ? "unidentified" :
			toplevel->application_id);
}

struct surface_origin_search {
	struct wlr_surface *surface;
	bool found;
	int lx;
	int ly;
};

static void find_surface_origin(struct wlr_scene_buffer *buffer,
		int sx, int sy, void *data) {
	struct surface_origin_search *search = data;
	if (search->found) {
		return;
	}
	struct wlr_scene_surface *scene_surface =
		wlr_scene_surface_try_from_buffer(buffer);
	if (scene_surface != NULL && scene_surface->surface == search->surface) {
		search->found = true;
		search->lx = sx;
		search->ly = sy;
	}
}

static bool pointer_constraint_origin(struct hyper_server *server,
		struct wlr_pointer_constraint_v1 *constraint, int *lx, int *ly) {
	struct surface_origin_search search = {
		.surface = constraint->surface,
	};
	wlr_scene_node_for_each_buffer(&server->scene->tree.node,
		find_surface_origin, &search);
	if (!search.found) {
		return false;
	}
	*lx = search.lx;
	*ly = search.ly;
	return true;
}

static void warp_to_constraint_hint(struct hyper_server *server,
		struct wlr_pointer_constraint_v1 *constraint) {
	if (constraint->type != WLR_POINTER_CONSTRAINT_V1_LOCKED ||
			!constraint->current.cursor_hint.enabled) {
		return;
	}
	int lx, ly;
	if (pointer_constraint_origin(server, constraint, &lx, &ly)) {
		wlr_cursor_warp_closest(server->cursor, NULL,
			lx + constraint->current.cursor_hint.x,
			ly + constraint->current.cursor_hint.y);
	}
}

static void warp_into_constraint_region(struct hyper_server *server,
		struct wlr_pointer_constraint_v1 *constraint) {
	if (constraint->type != WLR_POINTER_CONSTRAINT_V1_CONFINED) {
		return;
	}
	int lx, ly;
	if (!pointer_constraint_origin(server, constraint, &lx, &ly)) {
		return;
	}
	double sx = server->cursor->x - lx;
	double sy = server->cursor->y - ly;
	if (pixman_region32_contains_point(&constraint->region,
			(int)sx, (int)sy, NULL)) {
		return;
	}
	int rectangle_count = 0;
	pixman_box32_t *rectangles = pixman_region32_rectangles(
		&constraint->region, &rectangle_count);
	if (rectangle_count > 0) {
		double center_x = (rectangles[0].x1 + rectangles[0].x2) / 2.0;
		double center_y = (rectangles[0].y1 + rectangles[0].y2) / 2.0;
		wlr_cursor_warp_closest(server->cursor, NULL,
			lx + center_x, ly + center_y);
	}
}

static void set_active_pointer_constraint(struct hyper_server *server,
		struct wlr_pointer_constraint_v1 *constraint) {
	if (server->active_pointer_constraint == constraint) {
		return;
	}

	if (server->pointer_constraint_commit.link.next !=
			&server->pointer_constraint_commit.link) {
		wl_list_remove(&server->pointer_constraint_commit.link);
		wl_list_init(&server->pointer_constraint_commit.link);
	}

	struct wlr_pointer_constraint_v1 *previous =
		server->active_pointer_constraint;
	server->active_pointer_constraint = NULL;
	if (previous != NULL) {
		if (constraint == NULL) {
			warp_to_constraint_hint(server, previous);
		}
		wlr_pointer_constraint_v1_send_deactivated(previous);
		wlr_log(WLR_DEBUG, "deactivated pointer constraint");
	}

	if (constraint == NULL) {
		return;
	}

	server->active_pointer_constraint = constraint;
	warp_into_constraint_region(server, constraint);
	wlr_pointer_constraint_v1_send_activated(constraint);
	wlr_log(WLR_DEBUG, "activated %s pointer constraint",
		constraint->type == WLR_POINTER_CONSTRAINT_V1_LOCKED ?
			"locked" : "confined");
	wl_signal_add(&constraint->surface->events.commit,
		&server->pointer_constraint_commit);
}

static void pointer_constraint_surface_commit(
		struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, pointer_constraint_commit);
	if (server->active_pointer_constraint == NULL ||
			server->active_pointer_constraint->surface != data) {
		return;
	}
	warp_into_constraint_region(server, server->active_pointer_constraint);
}

static void pointer_constraint_set_region(
		struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_pointer_constraint *constraint =
		wl_container_of(listener, constraint, set_region);
	if (constraint->server->active_pointer_constraint == constraint->constraint) {
		warp_into_constraint_region(constraint->server, constraint->constraint);
	}
}

static void pointer_constraint_destroyed(
		struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_pointer_constraint *constraint =
		wl_container_of(listener, constraint, destroy);
	if (constraint->server->active_pointer_constraint == constraint->constraint) {
		warp_to_constraint_hint(constraint->server, constraint->constraint);
		constraint->server->active_pointer_constraint = NULL;
		if (constraint->server->pointer_constraint_commit.link.next !=
				&constraint->server->pointer_constraint_commit.link) {
			wl_list_remove(&constraint->server->pointer_constraint_commit.link);
			wl_list_init(&constraint->server->pointer_constraint_commit.link);
		}
	}
	wl_list_remove(&constraint->set_region.link);
	wl_list_remove(&constraint->destroy.link);
	free(constraint);
}

static void new_pointer_constraint(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, new_pointer_constraint);
	struct wlr_pointer_constraint_v1 *wlr_constraint = data;
	struct hyper_pointer_constraint *constraint = calloc(1, sizeof(*constraint));
	if (constraint == NULL) {
		wlr_log(WLR_ERROR, "failed to track pointer constraint");
		return;
	}
	constraint->server = server;
	constraint->constraint = wlr_constraint;
	constraint->set_region.notify = pointer_constraint_set_region;
	wl_signal_add(&wlr_constraint->events.set_region, &constraint->set_region);
	constraint->destroy.notify = pointer_constraint_destroyed;
	wl_signal_add(&wlr_constraint->events.destroy, &constraint->destroy);
	wlr_constraint->data = constraint;

	if (server->seat->pointer_state.focused_surface == wlr_constraint->surface) {
		set_active_pointer_constraint(server, wlr_constraint);
	}
}

static void update_idle_inhibition(struct hyper_server *server) {
	struct wlr_idle_inhibitor_v1 *inhibitor;
	bool inhibited = false;
	wl_list_for_each(inhibitor, &server->idle_inhibit_manager->inhibitors, link) {
		if (inhibitor->surface->mapped) {
			inhibited = true;
			break;
		}
	}
	wlr_idle_notifier_v1_set_inhibited(server->idle_notifier, inhibited);
}

static void idle_inhibitor_visibility_changed(
		struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_idle_inhibitor *inhibitor =
		wl_container_of(listener, inhibitor, map);
	update_idle_inhibition(inhibitor->server);
}

static void idle_inhibitor_unmapped(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_idle_inhibitor *inhibitor =
		wl_container_of(listener, inhibitor, unmap);
	update_idle_inhibition(inhibitor->server);
}

static void idle_inhibitor_destroyed(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_idle_inhibitor *inhibitor =
		wl_container_of(listener, inhibitor, destroy);
	struct hyper_server *server = inhibitor->server;
	wl_list_remove(&inhibitor->map.link);
	wl_list_remove(&inhibitor->unmap.link);
	wl_list_remove(&inhibitor->destroy.link);
	free(inhibitor);
	update_idle_inhibition(server);
}

static void new_idle_inhibitor(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, new_idle_inhibitor);
	struct wlr_idle_inhibitor_v1 *wlr_inhibitor = data;
	struct hyper_idle_inhibitor *inhibitor = calloc(1, sizeof(*inhibitor));
	if (inhibitor == NULL) {
		wlr_log(WLR_ERROR, "failed to track idle inhibitor");
		return;
	}

	inhibitor->server = server;
	inhibitor->inhibitor = wlr_inhibitor;
	inhibitor->map.notify = idle_inhibitor_visibility_changed;
	wl_signal_add(&wlr_inhibitor->surface->events.map, &inhibitor->map);
	inhibitor->unmap.notify = idle_inhibitor_unmapped;
	wl_signal_add(&wlr_inhibitor->surface->events.unmap, &inhibitor->unmap);
	inhibitor->destroy.notify = idle_inhibitor_destroyed;
	wl_signal_add(&wlr_inhibitor->events.destroy, &inhibitor->destroy);
	update_idle_inhibition(server);
}

void protocols_update_shortcuts_inhibition(struct hyper_server *server) {
	if (server->shortcuts_inhibit_manager == NULL || server->seat == NULL) {
		return;
	}
	struct wlr_surface *focused =
		server->seat->keyboard_state.focused_surface;
	struct wlr_keyboard_shortcuts_inhibitor_v1 *inhibitor;
	wl_list_for_each(inhibitor,
			&server->shortcuts_inhibit_manager->inhibitors, link) {
		const bool should_activate = !server->session_locked &&
			inhibitor->seat == server->seat && inhibitor->surface == focused;
		if (should_activate && !inhibitor->active) {
			wlr_keyboard_shortcuts_inhibitor_v1_activate(inhibitor);
		} else if (!should_activate && inhibitor->active) {
			wlr_keyboard_shortcuts_inhibitor_v1_deactivate(inhibitor);
		}
	}
}

bool protocols_shortcuts_inhibited(struct hyper_server *server) {
	if (server->shortcuts_inhibit_manager == NULL || server->seat == NULL ||
			server->session_locked) {
		return false;
	}
	struct wlr_surface *focused =
		server->seat->keyboard_state.focused_surface;
	struct wlr_keyboard_shortcuts_inhibitor_v1 *inhibitor;
	wl_list_for_each(inhibitor,
			&server->shortcuts_inhibit_manager->inhibitors, link) {
		if (inhibitor->active && inhibitor->seat == server->seat &&
				inhibitor->surface == focused) {
			return true;
		}
	}
	return false;
}

static void new_shortcuts_inhibitor(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_server *server =
		wl_container_of(listener, server, new_shortcuts_inhibitor);
	protocols_update_shortcuts_inhibition(server);
}

bool protocols_initialize(struct hyper_server *server) {
	server->screencopy_manager =
		wlr_screencopy_manager_v1_create(server->wl_display);
	server->export_dmabuf_manager =
		wlr_export_dmabuf_manager_v1_create(server->wl_display);
	server->output_capture_manager =
		wlr_ext_output_image_capture_source_manager_v1_create(
			server->wl_display, 1);
	server->image_copy_capture_manager =
		wlr_ext_image_copy_capture_manager_v1_create(server->wl_display, 1);
	server->xdg_output_manager = wlr_xdg_output_manager_v1_create(
		server->wl_display, server->output_layout);
	server->xdg_activation =
		wlr_xdg_activation_v1_create(server->wl_display);
	if (server->xdg_activation != NULL) {
		server->xdg_activation->token_timeout_msec = 10000;
	}
	server->single_pixel_buffer_manager =
		wlr_single_pixel_buffer_manager_v1_create(server->wl_display);
	server->relative_pointer_manager =
		wlr_relative_pointer_manager_v1_create(server->wl_display);
	server->pointer_constraints =
		wlr_pointer_constraints_v1_create(server->wl_display);
	server->pointer_gestures =
		wlr_pointer_gestures_v1_create(server->wl_display);
	server->idle_notifier = wlr_idle_notifier_v1_create(server->wl_display);
	server->idle_inhibit_manager =
		wlr_idle_inhibit_v1_create(server->wl_display);
	server->shortcuts_inhibit_manager =
		wlr_keyboard_shortcuts_inhibit_v1_create(server->wl_display);

	if (server->screencopy_manager == NULL ||
			server->export_dmabuf_manager == NULL ||
			server->output_capture_manager == NULL ||
			server->image_copy_capture_manager == NULL ||
			server->xdg_output_manager == NULL ||
			server->xdg_activation == NULL ||
			server->single_pixel_buffer_manager == NULL ||
			server->relative_pointer_manager == NULL ||
			server->pointer_constraints == NULL ||
			server->pointer_gestures == NULL ||
			server->idle_notifier == NULL ||
			server->idle_inhibit_manager == NULL ||
			server->shortcuts_inhibit_manager == NULL) {
		return false;
	}

	server->new_idle_inhibitor.notify = new_idle_inhibitor;
	wl_signal_add(&server->idle_inhibit_manager->events.new_inhibitor,
		&server->new_idle_inhibitor);
	server->new_shortcuts_inhibitor.notify = new_shortcuts_inhibitor;
	wl_signal_add(&server->shortcuts_inhibit_manager->events.new_inhibitor,
		&server->new_shortcuts_inhibitor);
	server->new_pointer_constraint.notify = new_pointer_constraint;
	wl_signal_add(&server->pointer_constraints->events.new_constraint,
		&server->new_pointer_constraint);
	server->pointer_constraint_commit.notify = pointer_constraint_surface_commit;
	wl_list_init(&server->pointer_constraint_commit.link);
	server->xdg_activation_new_token.notify = activation_new_token;
	wl_signal_add(&server->xdg_activation->events.new_token,
		&server->xdg_activation_new_token);
	server->xdg_activation_request.notify = activation_request;
	wl_signal_add(&server->xdg_activation->events.request_activate,
		&server->xdg_activation_request);
	return true;
}

void protocols_finish(struct hyper_server *server) {
	if (server->new_idle_inhibitor.link.prev != NULL) {
		wl_list_remove(&server->new_idle_inhibitor.link);
	}
	if (server->new_pointer_constraint.link.prev != NULL) {
		wl_list_remove(&server->new_pointer_constraint.link);
	}
	if (server->new_shortcuts_inhibitor.link.prev != NULL) {
		wl_list_remove(&server->new_shortcuts_inhibitor.link);
	}
	if (server->pointer_constraint_commit.link.next != NULL &&
			server->pointer_constraint_commit.link.next !=
			&server->pointer_constraint_commit.link) {
		wl_list_remove(&server->pointer_constraint_commit.link);
	}
	if (server->xdg_activation_new_token.link.prev != NULL) {
		wl_list_remove(&server->xdg_activation_new_token.link);
	}
	if (server->xdg_activation_request.link.prev != NULL) {
		wl_list_remove(&server->xdg_activation_request.link);
	}
}

void protocols_notify_activity(struct hyper_server *server) {
	if (server->idle_notifier != NULL && server->seat != NULL) {
		wlr_idle_notifier_v1_notify_activity(server->idle_notifier, server->seat);
	}
}

void protocols_update_pointer_constraint(struct hyper_server *server,
		struct wlr_surface *surface) {
	struct wlr_pointer_constraint_v1 *constraint = NULL;
	if (surface != NULL) {
		constraint = wlr_pointer_constraints_v1_constraint_for_surface(
			server->pointer_constraints, surface, server->seat);
	}
	set_active_pointer_constraint(server, constraint);
}

static bool confine_pointer_to(struct hyper_server *server,
		struct wlr_input_device *device, double target_lx, double target_ly) {
	struct wlr_pointer_constraint_v1 *constraint =
		server->active_pointer_constraint;
	if (constraint == NULL) {
		wlr_cursor_warp_closest(server->cursor, device, target_lx, target_ly);
		return true;
	}
	if (constraint->type == WLR_POINTER_CONSTRAINT_V1_LOCKED) {
		return false;
	}

	int origin_x, origin_y;
	if (!pointer_constraint_origin(server, constraint, &origin_x, &origin_y)) {
		return false;
	}
	double old_x = server->cursor->x - origin_x;
	double old_y = server->cursor->y - origin_y;
	double target_x = target_lx - origin_x;
	double target_y = target_ly - origin_y;
	double confined_x, confined_y;
	if (!wlr_region_confine(&constraint->region, old_x, old_y,
			target_x, target_y, &confined_x, &confined_y)) {
		warp_into_constraint_region(server, constraint);
		old_x = server->cursor->x - origin_x;
		old_y = server->cursor->y - origin_y;
		if (!wlr_region_confine(&constraint->region, old_x, old_y,
				target_x, target_y, &confined_x, &confined_y)) {
			return false;
		}
	}
	wlr_cursor_warp_closest(server->cursor, device,
		origin_x + confined_x, origin_y + confined_y);
	return true;
}

void protocols_cursor_move_relative(struct hyper_server *server,
		struct wlr_input_device *device, double delta_x, double delta_y) {
	if (server->active_pointer_constraint == NULL) {
		wlr_cursor_move(server->cursor, device, delta_x, delta_y);
		return;
	}
	confine_pointer_to(server, device,
		server->cursor->x + delta_x, server->cursor->y + delta_y);
}

void protocols_cursor_move_absolute(struct hyper_server *server,
		struct wlr_input_device *device, double x, double y) {
	if (server->active_pointer_constraint == NULL) {
		wlr_cursor_warp_absolute(server->cursor, device, x, y);
		return;
	}
	double target_lx, target_ly;
	wlr_cursor_absolute_to_layout_coords(server->cursor, device,
		x, y, &target_lx, &target_ly);
	confine_pointer_to(server, device, target_lx, target_ly);
}
