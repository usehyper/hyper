/*
 * Hyper compositor bootstrap, derived from wlroots TinyWL 0.20.2.
 * TinyWL is released under CC0-1.0. This derivative is being modularized
 * before product-specific policy and shell IPC are added.
 */
#include "server.h"

#include <inttypes.h>

static void identify_toplevel(struct hyper_toplevel *toplevel) {
	uid_t uid;
	gid_t gid;
	wl_client_get_credentials(toplevel->xdg_toplevel->base->client->client,
		&toplevel->pid, &uid, &gid);
	(void)uid;
	(void)gid;
	toplevel->is_shell = toplevel->server->shell_pid > 0 &&
		toplevel->pid == toplevel->server->shell_pid;
	if (!toplevel->is_shell && toplevel->xdg_toplevel->app_id != NULL &&
			strcmp(toplevel->xdg_toplevel->app_id, "hyper-shell") == 0) {
		wlr_log(WLR_ERROR,
			"rejected hyper-shell role claim from unauthorized pid %ld",
			(long)toplevel->pid);
	}

	if (toplevel->is_shell) {
		strcpy(toplevel->application_id, "shell");
		return;
	}

	char path[64];
	snprintf(path, sizeof(path), "/proc/%ld/cgroup", (long)toplevel->pid);
	FILE *file = fopen(path, "r");
	char line[1024];
	while (file != NULL && fgets(line, sizeof(line), file) != NULL) {
		char *scope = strstr(line, "/hyper-app-");
		if (scope == NULL) {
			continue;
		}
		scope += strlen("/hyper-app-");
		char *suffix = strstr(scope, ".scope");
		if (suffix == NULL) {
			continue;
		}
		char *timestamp = suffix;
		while (timestamp > scope && timestamp[-1] != '-') {
			timestamp--;
		}
		if (timestamp <= scope || (size_t)(timestamp - scope - 1) >=
				sizeof(toplevel->application_id)) {
			continue;
		}
		memcpy(toplevel->application_id, scope,
			(size_t)(timestamp - scope - 1));
		toplevel->application_id[timestamp - scope - 1] = '\0';
		break;
	}
	if (file != NULL) {
		fclose(file);
	}
	if (toplevel->application_id[0] == '\0' &&
			toplevel->xdg_toplevel->app_id != NULL) {
		snprintf(toplevel->application_id,
			sizeof(toplevel->application_id), "%s",
			toplevel->xdg_toplevel->app_id);
	}
}

static void position_toplevel(struct hyper_toplevel *toplevel,
		const struct wlr_box *output_box) {
	struct wlr_box *geometry = &toplevel->xdg_toplevel->base->geometry;
	const int stage_x = toplevel->is_shell ? output_box->x : output_box->x + 88;
	const int stage_y = toplevel->is_shell ? output_box->y : output_box->y + 54;
	wlr_scene_node_set_position(&toplevel->scene_tree->node,
		stage_x - geometry->x, stage_y - geometry->y);
}

static void configure_toplevel(struct hyper_toplevel *toplevel) {
	struct wlr_box output_box;
	wlr_output_layout_get_box(toplevel->server->output_layout, NULL, &output_box);
	if (output_box.width <= 0 || output_box.height <= 0) {
		return;
	}

	const int stage_width = toplevel->is_shell ? output_box.width : output_box.width - 88;
	const int stage_height = toplevel->is_shell ? output_box.height : output_box.height - 54;
	wlr_xdg_toplevel_set_maximized(toplevel->xdg_toplevel, true);
	wlr_xdg_toplevel_set_size(toplevel->xdg_toplevel, stage_width, stage_height);
	position_toplevel(toplevel, &output_box);
}

void configure_all_toplevels(struct hyper_server *server) {
	struct hyper_toplevel *toplevel;
	wl_list_for_each(toplevel, &server->toplevels, link) {
		configure_toplevel(toplevel);
	}
	xwayland_configure_all(server);
}

static void xdg_toplevel_map(struct wl_listener *listener, void *data) {
	(void)data;
	/* Called when the surface is mapped, or ready to display on-screen. */
	struct hyper_toplevel *toplevel = wl_container_of(listener, toplevel, map);
	identify_toplevel(toplevel);

	wl_list_insert(&toplevel->server->toplevels, &toplevel->link);

	configure_toplevel(toplevel);
	if (toplevel->is_shell) {
		wlr_scene_node_lower_to_bottom(&toplevel->scene_tree->node);
	}
	focus_toplevel(toplevel);
	session_lock_raise(toplevel->server);
	ipc_surface_added(toplevel);
}

static void xdg_toplevel_unmap(struct wl_listener *listener, void *data) {
	(void)data;
	/* Called when the surface is unmapped, and should no longer be shown. */
	struct hyper_toplevel *toplevel = wl_container_of(listener, toplevel, unmap);
	const bool was_focused = toplevel->server->seat->keyboard_state.focused_surface ==
		toplevel->xdg_toplevel->base->surface;
	ipc_surface_removed(toplevel);

	/* Reset the cursor mode if the grabbed toplevel was unmapped. */
	if (toplevel == toplevel->server->grabbed_toplevel) {
		reset_cursor_mode(toplevel->server);
	}

	wl_list_remove(&toplevel->link);
	if (was_focused) {
		text_input_set_focus(toplevel->server, NULL);
		struct hyper_toplevel *candidate;
		struct hyper_toplevel *shell = NULL;
		wl_list_for_each(candidate, &toplevel->server->toplevels, link) {
			if (candidate->is_shell) {
				shell = candidate;
				continue;
			}
			focus_toplevel(candidate);
			return;
		}
		focus_toplevel(shell);
	}
}

static void xdg_toplevel_commit(struct wl_listener *listener, void *data) {
	(void)data;
	/* Called when a new surface state is committed. */
	struct hyper_toplevel *toplevel = wl_container_of(listener, toplevel, commit);

	if (toplevel->xdg_toplevel->base->initial_commit) {
		/* When an xdg_surface performs an initial commit, the compositor must
		 * reply with a configure so the client can map the surface. hyper
		 * configures the xdg_toplevel with 0,0 size to let the client pick the
		 * dimensions itself. */
		configure_toplevel(toplevel);
		if (toplevel->decoration != NULL) {
			wlr_xdg_toplevel_decoration_v1_set_mode(toplevel->decoration,
				WLR_XDG_TOPLEVEL_DECORATION_V1_MODE_SERVER_SIDE);
		}
	} else {
		struct wlr_box output_box;
		wlr_output_layout_get_box(toplevel->server->output_layout, NULL, &output_box);
		position_toplevel(toplevel, &output_box);
	}
}

static void xdg_toplevel_destroy(struct wl_listener *listener, void *data) {
	(void)data;
	/* Called when the xdg_toplevel is destroyed. */
	struct hyper_toplevel *toplevel = wl_container_of(listener, toplevel, destroy);

	wl_list_remove(&toplevel->map.link);
	wl_list_remove(&toplevel->unmap.link);
	wl_list_remove(&toplevel->commit.link);
	wl_list_remove(&toplevel->destroy.link);
	wl_list_remove(&toplevel->request_move.link);
	wl_list_remove(&toplevel->request_resize.link);
	wl_list_remove(&toplevel->request_maximize.link);
	wl_list_remove(&toplevel->request_fullscreen.link);
	wl_list_remove(&toplevel->set_app_id.link);
	wl_list_remove(&toplevel->set_title.link);
	if (toplevel->decoration_state != NULL) {
		toplevel->decoration_state->toplevel = NULL;
		toplevel->decoration_state = NULL;
	}

	free(toplevel);
}

static void xdg_toplevel_set_app_id(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_toplevel *toplevel =
		wl_container_of(listener, toplevel, set_app_id);
	identify_toplevel(toplevel);
	if (toplevel->xdg_toplevel->base->initialized) {
		configure_toplevel(toplevel);
	}
	if (toplevel->is_shell) {
		wlr_scene_node_lower_to_bottom(&toplevel->scene_tree->node);
	}
}

static void xdg_toplevel_set_title(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_toplevel *toplevel =
		wl_container_of(listener, toplevel, set_title);
	ipc_surface_updated(toplevel);
}

static void begin_interactive(struct hyper_toplevel *toplevel,
		enum hyper_cursor_mode mode, uint32_t edges) {
	/* This function sets up an interactive move or resize operation, where the
	 * compositor stops propagating pointer events to clients and instead
	 * consumes them itself, to move or resize windows. */
	struct hyper_server *server = toplevel->server;

	server->grabbed_toplevel = toplevel;
	server->cursor_mode = mode;

	if (mode == TINYWL_CURSOR_MOVE) {
		server->grab_x = server->cursor->x - toplevel->scene_tree->node.x;
		server->grab_y = server->cursor->y - toplevel->scene_tree->node.y;
	} else {
		struct wlr_box *geo_box = &toplevel->xdg_toplevel->base->geometry;

		double border_x = (toplevel->scene_tree->node.x + geo_box->x) +
			((edges & WLR_EDGE_RIGHT) ? geo_box->width : 0);
		double border_y = (toplevel->scene_tree->node.y + geo_box->y) +
			((edges & WLR_EDGE_BOTTOM) ? geo_box->height : 0);
		server->grab_x = server->cursor->x - border_x;
		server->grab_y = server->cursor->y - border_y;

		server->grab_geobox = *geo_box;
		server->grab_geobox.x += toplevel->scene_tree->node.x;
		server->grab_geobox.y += toplevel->scene_tree->node.y;

		server->resize_edges = edges;
	}
}

static bool validate_interactive_request(struct hyper_toplevel *toplevel,
		struct wlr_seat_client *seat_client, uint32_t serial,
		const char *operation) {
	struct hyper_server *server = toplevel->server;
	if (server->session_locked || seat_client == NULL ||
			seat_client->seat != server->seat ||
			!wlr_seat_validate_pointer_grab_serial(server->seat,
				toplevel->xdg_toplevel->base->surface, serial)) {
		wlr_log(WLR_ERROR, "rejected xdg %s request serial=%" PRIu32,
			operation, serial);
		return false;
	}
	wlr_log(WLR_INFO, "accepted xdg %s request serial=%" PRIu32,
		operation, serial);
	return true;
}

static void xdg_toplevel_request_move(
		struct wl_listener *listener, void *data) {
	struct wlr_xdg_toplevel_move_event *event = data;
	struct hyper_toplevel *toplevel = wl_container_of(listener, toplevel, request_move);
	if (!validate_interactive_request(toplevel, event->seat,
			event->serial, "move")) {
		return;
	}
	begin_interactive(toplevel, TINYWL_CURSOR_MOVE, 0);
}

static void xdg_toplevel_request_resize(
		struct wl_listener *listener, void *data) {
	struct wlr_xdg_toplevel_resize_event *event = data;
	struct hyper_toplevel *toplevel = wl_container_of(listener, toplevel, request_resize);
	if (!validate_interactive_request(toplevel, event->seat,
			event->serial, "resize")) {
		return;
	}
	begin_interactive(toplevel, TINYWL_CURSOR_RESIZE, event->edges);
}

static void xdg_toplevel_request_maximize(
		struct wl_listener *listener, void *data) {
	(void)data;
	/* This event is raised when a client would like to maximize itself,
	 * typically because the user clicked on the maximize button on client-side
	 * decorations. hyper doesn't support maximization, but to conform to
	 * xdg-shell protocol we still must send a configure.
	 * wlr_xdg_surface_schedule_configure() is used to send an empty reply.
	 * However, if the request was sent before an initial commit, we don't do
	 * anything and let the client finish the initial surface setup. */
	struct hyper_toplevel *toplevel =
		wl_container_of(listener, toplevel, request_maximize);
	if (toplevel->xdg_toplevel->base->initialized) {
		wlr_xdg_surface_schedule_configure(toplevel->xdg_toplevel->base);
	}
}

static void xdg_toplevel_request_fullscreen(
		struct wl_listener *listener, void *data) {
	(void)data;
	/* Just as with request_maximize, we must send a configure here. */
	struct hyper_toplevel *toplevel =
		wl_container_of(listener, toplevel, request_fullscreen);
	if (toplevel->xdg_toplevel->base->initialized) {
		wlr_xdg_surface_schedule_configure(toplevel->xdg_toplevel->base);
	}
}

void server_new_xdg_toplevel(struct wl_listener *listener, void *data) {
	/* This event is raised when a client creates a new toplevel (application window). */
	struct hyper_server *server = wl_container_of(listener, server, new_xdg_toplevel);
	struct wlr_xdg_toplevel *xdg_toplevel = data;

	/* Allocate a hyper_toplevel for this surface */
	struct hyper_toplevel *toplevel = calloc(1, sizeof(*toplevel));
	toplevel->server = server;
	toplevel->xdg_toplevel = xdg_toplevel;
	toplevel->surface_id = ++server->next_surface_id;
	xdg_toplevel->base->surface->data = toplevel;
	toplevel->scene_tree =
		wlr_scene_xdg_surface_create(&toplevel->server->scene->tree, xdg_toplevel->base);
	toplevel->scene_tree->node.data = toplevel;
	xdg_toplevel->base->data = toplevel->scene_tree;
	session_lock_raise(server);

	/* Listen to the various events it can emit */
	toplevel->map.notify = xdg_toplevel_map;
	wl_signal_add(&xdg_toplevel->base->surface->events.map, &toplevel->map);
	toplevel->unmap.notify = xdg_toplevel_unmap;
	wl_signal_add(&xdg_toplevel->base->surface->events.unmap, &toplevel->unmap);
	toplevel->commit.notify = xdg_toplevel_commit;
	wl_signal_add(&xdg_toplevel->base->surface->events.commit, &toplevel->commit);

	toplevel->destroy.notify = xdg_toplevel_destroy;
	wl_signal_add(&xdg_toplevel->events.destroy, &toplevel->destroy);

	/* cotd */
	toplevel->request_move.notify = xdg_toplevel_request_move;
	wl_signal_add(&xdg_toplevel->events.request_move, &toplevel->request_move);
	toplevel->request_resize.notify = xdg_toplevel_request_resize;
	wl_signal_add(&xdg_toplevel->events.request_resize, &toplevel->request_resize);
	toplevel->request_maximize.notify = xdg_toplevel_request_maximize;
	wl_signal_add(&xdg_toplevel->events.request_maximize, &toplevel->request_maximize);
	toplevel->request_fullscreen.notify = xdg_toplevel_request_fullscreen;
	wl_signal_add(&xdg_toplevel->events.request_fullscreen, &toplevel->request_fullscreen);
	toplevel->set_app_id.notify = xdg_toplevel_set_app_id;
	wl_signal_add(&xdg_toplevel->events.set_app_id, &toplevel->set_app_id);
	toplevel->set_title.notify = xdg_toplevel_set_title;
	wl_signal_add(&xdg_toplevel->events.set_title, &toplevel->set_title);
}

static void xdg_popup_commit(struct wl_listener *listener, void *data) {
	(void)data;
	/* Called when a new surface state is committed. */
	struct hyper_popup *popup = wl_container_of(listener, popup, commit);

	if (popup->xdg_popup->base->initial_commit) {
		/* When an xdg_surface performs an initial commit, the compositor must
		 * reply with a configure so the client can map the surface.
		 * hyper sends an empty configure. A more sophisticated compositor
		 * might change an xdg_popup's geometry to ensure it's not positioned
		 * off-screen, for example. */
		wlr_xdg_surface_schedule_configure(popup->xdg_popup->base);
	}
}

static void xdg_popup_destroy(struct wl_listener *listener, void *data) {
	(void)data;
	/* Called when the xdg_popup is destroyed. */
	struct hyper_popup *popup = wl_container_of(listener, popup, destroy);

	wl_list_remove(&popup->commit.link);
	wl_list_remove(&popup->destroy.link);

	free(popup);
}

void server_new_xdg_popup(struct wl_listener *listener, void *data) {
	(void)listener;
	/* This event is raised when a client creates a new popup. */
	struct wlr_xdg_popup *xdg_popup = data;

	struct hyper_popup *popup = calloc(1, sizeof(*popup));
	popup->xdg_popup = xdg_popup;

	/* We must add xdg popups to the scene graph so they get rendered. The
	 * wlroots scene graph provides a helper for this, but to use it we must
	 * provide the proper parent scene node of the xdg popup. To enable this,
	 * we always set the user data field of xdg_surfaces to the corresponding
	 * scene node. */
	struct wlr_xdg_surface *parent = wlr_xdg_surface_try_from_wlr_surface(xdg_popup->parent);
	assert(parent != NULL);
	struct wlr_scene_tree *parent_tree = parent->data;
	xdg_popup->base->data = wlr_scene_xdg_surface_create(parent_tree, xdg_popup->base);

	popup->commit.notify = xdg_popup_commit;
	wl_signal_add(&xdg_popup->base->surface->events.commit, &popup->commit);

	popup->destroy.notify = xdg_popup_destroy;
	wl_signal_add(&xdg_popup->events.destroy, &popup->destroy);
}
