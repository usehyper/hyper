#include "server.h"

#include <inttypes.h>

static void reject_drag(struct wlr_drag *drag, uint32_t serial,
		const char *reason) {
	wlr_log(WLR_ERROR, "rejected drag serial=%" PRIu32 ": %s",
		serial, reason);
	if (drag->source != NULL) {
		wlr_data_source_destroy(drag->source);
	}
}

static void request_start_drag(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, request_start_drag);
	struct wlr_seat_request_start_drag_event *event = data;
	if (server->session_locked) {
		reject_drag(event->drag, event->serial, "session is locked");
		return;
	}

	if (wlr_seat_validate_pointer_grab_serial(server->seat,
			event->origin, event->serial)) {
		wlr_seat_start_pointer_drag(server->seat, event->drag, event->serial);
		return;
	}

	struct wlr_touch_point *point = NULL;
	if (wlr_seat_validate_touch_grab_serial(server->seat,
			event->origin, event->serial, &point)) {
		wlr_seat_start_touch_drag(server->seat, event->drag,
			event->serial, point);
		return;
	}

	reject_drag(event->drag, event->serial,
		"pointer or touch grab serial is invalid");
}

static void drag_destroyed(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_server *server =
		wl_container_of(listener, server, drag_destroy);
	server->drag_active = false;
	wl_list_remove(&server->drag_destroy.link);
	wl_list_init(&server->drag_destroy.link);
	wlr_scene_node_set_enabled(&server->drag_icon_tree->node, false);
	wlr_log(WLR_INFO, "drag-and-drop operation finished");
}

static void start_drag(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, start_drag);
	struct wlr_drag *drag = data;
	server->drag_active = true;
	dnd_update_position(server, server->cursor->x, server->cursor->y);

	if (drag->icon != NULL) {
		if (wlr_scene_drag_icon_create(server->drag_icon_tree,
				drag->icon) == NULL) {
			wlr_log(WLR_ERROR, "failed to create drag icon scene node");
		}
	}
	wlr_scene_node_set_enabled(&server->drag_icon_tree->node, true);
	wlr_scene_node_raise_to_top(&server->drag_icon_tree->node);
	session_lock_raise(server);
	server->drag_destroy.notify = drag_destroyed;
	wl_signal_add(&drag->events.destroy, &server->drag_destroy);
	wlr_log(WLR_INFO, "drag-and-drop operation started");
}

bool dnd_initialize(struct hyper_server *server) {
	server->drag_icon_tree = wlr_scene_tree_create(&server->scene->tree);
	if (server->drag_icon_tree == NULL) {
		return false;
	}
	wlr_scene_node_set_enabled(&server->drag_icon_tree->node, false);
	wl_list_init(&server->drag_destroy.link);
	server->request_start_drag.notify = request_start_drag;
	wl_signal_add(&server->seat->events.request_start_drag,
		&server->request_start_drag);
	server->start_drag.notify = start_drag;
	wl_signal_add(&server->seat->events.start_drag, &server->start_drag);
	return true;
}

void dnd_update_position(struct hyper_server *server, double lx, double ly) {
	if (!server->drag_active) {
		return;
	}
	wlr_scene_node_set_position(&server->drag_icon_tree->node,
		(int)lx, (int)ly);
}

void dnd_cancel(struct hyper_server *server) {
	if (server->seat->drag != NULL && server->seat->drag->source != NULL) {
		wlr_data_source_destroy(server->seat->drag->source);
	}
}

void dnd_finish(struct hyper_server *server) {
	dnd_cancel(server);
	if (server->drag_destroy.link.next != &server->drag_destroy.link) {
		wl_list_remove(&server->drag_destroy.link);
	}
	wl_list_remove(&server->request_start_drag.link);
	wl_list_remove(&server->start_drag.link);
}
