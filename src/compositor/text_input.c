#include "server.h"

struct hyper_text_input {
	struct wl_list link;
	struct hyper_input_relay *relay;
	struct wlr_text_input_v3 *text_input;
	struct wlr_surface *pending_surface;
	struct wl_listener pending_surface_destroy;
	struct wl_listener enable;
	struct wl_listener commit;
	struct wl_listener disable;
	struct wl_listener destroy;
};

struct hyper_input_popup {
	struct wl_list link;
	struct hyper_input_relay *relay;
	struct wlr_input_popup_surface_v2 *popup;
	struct wlr_scene_tree *scene_tree;
	struct wl_listener map;
	struct wl_listener unmap;
	struct wl_listener commit;
	struct wl_listener destroy;
};

struct hyper_input_relay {
	struct hyper_server *server;
	struct wl_list text_inputs;
	struct wl_list popups;
	struct wlr_input_method_v2 *input_method;
	struct wl_listener new_text_input;
	struct wl_listener text_input_manager_destroy;
	struct wl_listener new_input_method;
	struct wl_listener input_method_manager_destroy;
	struct wl_listener input_method_commit;
	struct wl_listener input_method_grab_keyboard;
	struct wl_listener input_method_new_popup;
	struct wl_listener input_method_destroy;
	struct wl_listener keyboard_grab_destroy;
};

static struct hyper_text_input *focused_text_input(
		struct hyper_input_relay *relay) {
	struct hyper_text_input *text_input;
	wl_list_for_each(text_input, &relay->text_inputs, link) {
		if (text_input->text_input->focused_surface != NULL) {
			return text_input;
		}
	}
	return NULL;
}

static void set_pending_surface(struct hyper_text_input *text_input,
		struct wlr_surface *surface) {
	if (text_input->pending_surface_destroy.link.next != NULL &&
			text_input->pending_surface_destroy.link.next !=
			&text_input->pending_surface_destroy.link) {
		wl_list_remove(&text_input->pending_surface_destroy.link);
	}
	wl_list_init(&text_input->pending_surface_destroy.link);
	text_input->pending_surface = surface;
	if (surface != NULL) {
		wl_signal_add(&surface->events.destroy,
			&text_input->pending_surface_destroy);
	}
}

static void pending_surface_destroyed(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_text_input *text_input =
		wl_container_of(listener, text_input, pending_surface_destroy);
	text_input->pending_surface = NULL;
	wl_list_remove(&text_input->pending_surface_destroy.link);
	wl_list_init(&text_input->pending_surface_destroy.link);
}

static void send_input_method_state(struct hyper_text_input *text_input) {
	struct wlr_input_method_v2 *input_method = text_input->relay->input_method;
	struct wlr_text_input_v3 *input = text_input->text_input;
	if (input_method == NULL) {
		return;
	}
	if (input->active_features & WLR_TEXT_INPUT_V3_FEATURE_SURROUNDING_TEXT) {
		wlr_input_method_v2_send_surrounding_text(input_method,
			input->current.surrounding.text,
			input->current.surrounding.cursor,
			input->current.surrounding.anchor);
	}
	wlr_input_method_v2_send_text_change_cause(input_method,
		input->current.text_change_cause);
	if (input->active_features & WLR_TEXT_INPUT_V3_FEATURE_CONTENT_TYPE) {
		wlr_input_method_v2_send_content_type(input_method,
			input->current.content_type.hint,
			input->current.content_type.purpose);
	}
	wlr_input_method_v2_send_done(input_method);
}

static void disable_text_input(struct hyper_text_input *text_input) {
	if (text_input->relay->input_method == NULL) {
		return;
	}
	wlr_input_method_v2_send_deactivate(text_input->relay->input_method);
	send_input_method_state(text_input);
}

static void refresh_popup(struct hyper_input_popup *popup) {
	if (popup->scene_tree != NULL) {
		wlr_scene_node_destroy(&popup->scene_tree->node);
		popup->scene_tree = NULL;
	}
	struct hyper_text_input *text_input = focused_text_input(popup->relay);
	if (text_input == NULL || !popup->popup->surface->mapped) {
		return;
	}
	struct wlr_surface *surface = text_input->text_input->focused_surface;
	struct hyper_toplevel *toplevel = surface != NULL ? surface->data : NULL;
	if (toplevel == NULL ||
			toplevel->xdg_toplevel->base->surface != surface) {
		wlr_log(WLR_DEBUG, "cannot place input-method popup for non-toplevel focus");
		return;
	}

	popup->scene_tree = wlr_scene_tree_create(toplevel->scene_tree);
	if (popup->scene_tree == NULL || wlr_scene_subsurface_tree_create(
			popup->scene_tree, popup->popup->surface) == NULL) {
		if (popup->scene_tree != NULL) {
			wlr_scene_node_destroy(&popup->scene_tree->node);
			popup->scene_tree = NULL;
		}
		wlr_log(WLR_ERROR, "failed to create input-method popup scene");
		return;
	}

	struct wlr_box cursor = {0};
	if (text_input->text_input->current.features &
			WLR_TEXT_INPUT_V3_FEATURE_CURSOR_RECTANGLE) {
		cursor = text_input->text_input->current.cursor_rectangle;
	}
	int x = cursor.x;
	int y = cursor.y + cursor.height;
	int parent_x, parent_y;
	wlr_scene_node_coords(&toplevel->scene_tree->node, &parent_x, &parent_y);
	struct wlr_box output_box;
	wlr_output_layout_get_box(popup->relay->server->output_layout,
		NULL, &output_box);
	int popup_width = popup->popup->surface->current.width;
	int popup_height = popup->popup->surface->current.height;
	if (parent_x + x + popup_width > output_box.x + output_box.width) {
		x = cursor.x + cursor.width - popup_width;
	}
	if (parent_y + y + popup_height > output_box.y + output_box.height) {
		y = cursor.y - popup_height;
	}
	wlr_scene_node_set_position(&popup->scene_tree->node, x, y);
	struct wlr_box popup_cursor = {
		.x = cursor.x - x,
		.y = cursor.y - y,
		.width = cursor.width,
		.height = cursor.height,
	};
	wlr_input_popup_surface_v2_send_text_input_rectangle(
		popup->popup, &popup_cursor);
}

static void refresh_popups(struct hyper_input_relay *relay) {
	struct hyper_input_popup *popup;
	wl_list_for_each(popup, &relay->popups, link) {
		refresh_popup(popup);
	}
}

static void text_input_enable(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_text_input *text_input =
		wl_container_of(listener, text_input, enable);
	if (text_input->text_input->focused_surface == NULL ||
			text_input->relay->input_method == NULL) {
		return;
	}
	wlr_input_method_v2_send_activate(text_input->relay->input_method);
	send_input_method_state(text_input);
}

static void text_input_commit(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_text_input *text_input =
		wl_container_of(listener, text_input, commit);
	if (text_input->text_input->focused_surface == NULL ||
			!text_input->text_input->current_enabled) {
		return;
	}
	send_input_method_state(text_input);
	refresh_popups(text_input->relay);
}

static void text_input_disable(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_text_input *text_input =
		wl_container_of(listener, text_input, disable);
	if (text_input->text_input->focused_surface != NULL) {
		disable_text_input(text_input);
	}
}

static void text_input_destroy(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_text_input *text_input =
		wl_container_of(listener, text_input, destroy);
	if (text_input->text_input->current_enabled) {
		disable_text_input(text_input);
	}
	set_pending_surface(text_input, NULL);
	wl_list_remove(&text_input->enable.link);
	wl_list_remove(&text_input->commit.link);
	wl_list_remove(&text_input->disable.link);
	wl_list_remove(&text_input->destroy.link);
	wl_list_remove(&text_input->link);
	free(text_input);
}

static void new_text_input(struct wl_listener *listener, void *data) {
	struct hyper_input_relay *relay =
		wl_container_of(listener, relay, new_text_input);
	struct wlr_text_input_v3 *wlr_text_input = data;
	if (wlr_text_input->seat != relay->server->seat) {
		return;
	}
	struct hyper_text_input *text_input = calloc(1, sizeof(*text_input));
	if (text_input == NULL) {
		wlr_log(WLR_ERROR, "failed to track text-input client");
		return;
	}
	text_input->relay = relay;
	text_input->text_input = wlr_text_input;
	wl_list_init(&text_input->pending_surface_destroy.link);
	text_input->pending_surface_destroy.notify = pending_surface_destroyed;
	text_input->enable.notify = text_input_enable;
	wl_signal_add(&wlr_text_input->events.enable, &text_input->enable);
	text_input->commit.notify = text_input_commit;
	wl_signal_add(&wlr_text_input->events.commit, &text_input->commit);
	text_input->disable.notify = text_input_disable;
	wl_signal_add(&wlr_text_input->events.disable, &text_input->disable);
	text_input->destroy.notify = text_input_destroy;
	wl_signal_add(&wlr_text_input->events.destroy, &text_input->destroy);
	wl_list_insert(&relay->text_inputs, &text_input->link);

	struct wlr_surface *focused =
		relay->server->seat->keyboard_state.focused_surface;
	if (focused != NULL && wl_resource_get_client(wlr_text_input->resource) ==
			wl_resource_get_client(focused->resource)) {
		if (relay->input_method != NULL) {
			wlr_text_input_v3_send_enter(wlr_text_input, focused);
		} else {
			set_pending_surface(text_input, focused);
		}
	}
}

static void input_method_commit(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_input_relay *relay =
		wl_container_of(listener, relay, input_method_commit);
	struct hyper_text_input *text_input = focused_text_input(relay);
	if (text_input == NULL) {
		return;
	}
	struct wlr_input_method_v2_state *state = &relay->input_method->current;
	if (state->preedit.text != NULL) {
		wlr_text_input_v3_send_preedit_string(text_input->text_input,
			state->preedit.text, state->preedit.cursor_begin,
			state->preedit.cursor_end);
	}
	if (state->commit_text != NULL) {
		wlr_text_input_v3_send_commit_string(text_input->text_input,
			state->commit_text);
	}
	if (state->delete.before_length != 0 || state->delete.after_length != 0) {
		wlr_text_input_v3_send_delete_surrounding_text(text_input->text_input,
			state->delete.before_length, state->delete.after_length);
	}
	wlr_text_input_v3_send_done(text_input->text_input);
}

static void keyboard_grab_destroyed(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_input_relay *relay =
		wl_container_of(listener, relay, keyboard_grab_destroy);
	wl_list_remove(&relay->keyboard_grab_destroy.link);
	wl_list_init(&relay->keyboard_grab_destroy.link);
}

static void input_method_grab_keyboard(
		struct wl_listener *listener, void *data) {
	struct hyper_input_relay *relay =
		wl_container_of(listener, relay, input_method_grab_keyboard);
	struct wlr_input_method_keyboard_grab_v2 *grab = data;
	struct wlr_keyboard *keyboard = wlr_seat_get_keyboard(relay->server->seat);
	wlr_input_method_keyboard_grab_v2_set_keyboard(grab, keyboard);
	if (relay->keyboard_grab_destroy.link.next !=
			&relay->keyboard_grab_destroy.link) {
		wl_list_remove(&relay->keyboard_grab_destroy.link);
	}
	relay->keyboard_grab_destroy.notify = keyboard_grab_destroyed;
	wl_signal_add(&grab->events.destroy, &relay->keyboard_grab_destroy);
}

static void popup_map(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_input_popup *popup = wl_container_of(listener, popup, map);
	refresh_popup(popup);
}

static void popup_unmap(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_input_popup *popup = wl_container_of(listener, popup, unmap);
	if (popup->scene_tree != NULL) {
		wlr_scene_node_destroy(&popup->scene_tree->node);
		popup->scene_tree = NULL;
	}
}

static void popup_commit(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_input_popup *popup = wl_container_of(listener, popup, commit);
	if (popup->popup->surface->mapped) {
		refresh_popup(popup);
	}
}

static void popup_destroy(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_input_popup *popup = wl_container_of(listener, popup, destroy);
	if (popup->scene_tree != NULL) {
		wlr_scene_node_destroy(&popup->scene_tree->node);
	}
	wl_list_remove(&popup->map.link);
	wl_list_remove(&popup->unmap.link);
	wl_list_remove(&popup->commit.link);
	wl_list_remove(&popup->destroy.link);
	wl_list_remove(&popup->link);
	free(popup);
}

static void input_method_new_popup(struct wl_listener *listener, void *data) {
	struct hyper_input_relay *relay =
		wl_container_of(listener, relay, input_method_new_popup);
	struct hyper_input_popup *popup = calloc(1, sizeof(*popup));
	if (popup == NULL) {
		wlr_log(WLR_ERROR, "failed to track input-method popup");
		return;
	}
	popup->relay = relay;
	popup->popup = data;
	popup->map.notify = popup_map;
	wl_signal_add(&popup->popup->surface->events.map, &popup->map);
	popup->unmap.notify = popup_unmap;
	wl_signal_add(&popup->popup->surface->events.unmap, &popup->unmap);
	popup->commit.notify = popup_commit;
	wl_signal_add(&popup->popup->surface->events.commit, &popup->commit);
	popup->destroy.notify = popup_destroy;
	wl_signal_add(&popup->popup->events.destroy, &popup->destroy);
	wl_list_insert(&relay->popups, &popup->link);
}

static void input_method_destroy(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_input_relay *relay =
		wl_container_of(listener, relay, input_method_destroy);
	wl_list_remove(&relay->input_method_commit.link);
	wl_list_remove(&relay->input_method_grab_keyboard.link);
	wl_list_remove(&relay->input_method_new_popup.link);
	wl_list_remove(&relay->input_method_destroy.link);
	relay->input_method = NULL;
	struct hyper_text_input *text_input = focused_text_input(relay);
	if (text_input != NULL) {
		set_pending_surface(text_input,
			text_input->text_input->focused_surface);
		wlr_text_input_v3_send_leave(text_input->text_input);
	}
	refresh_popups(relay);
}

static void new_input_method(struct wl_listener *listener, void *data) {
	struct hyper_input_relay *relay =
		wl_container_of(listener, relay, new_input_method);
	struct wlr_input_method_v2 *input_method = data;
	if (input_method->seat != relay->server->seat) {
		return;
	}
	if (relay->input_method != NULL) {
		wlr_log(WLR_INFO, "rejecting second input method on seat0");
		wlr_input_method_v2_send_unavailable(input_method);
		return;
	}
	relay->input_method = input_method;
	relay->input_method_commit.notify = input_method_commit;
	wl_signal_add(&input_method->events.commit, &relay->input_method_commit);
	relay->input_method_grab_keyboard.notify = input_method_grab_keyboard;
	wl_signal_add(&input_method->events.grab_keyboard,
		&relay->input_method_grab_keyboard);
	relay->input_method_new_popup.notify = input_method_new_popup;
	wl_signal_add(&input_method->events.new_popup_surface,
		&relay->input_method_new_popup);
	relay->input_method_destroy.notify = input_method_destroy;
	wl_signal_add(&input_method->events.destroy, &relay->input_method_destroy);

	struct hyper_text_input *text_input;
	wl_list_for_each(text_input, &relay->text_inputs, link) {
		if (text_input->pending_surface != NULL) {
			struct wlr_surface *surface = text_input->pending_surface;
			wlr_text_input_v3_send_enter(text_input->text_input, surface);
			set_pending_surface(text_input, NULL);
			break;
		}
	}
}

static void manager_destroyed(struct wl_listener *listener, void *data) {
	(void)data;
	wl_list_remove(&listener->link);
	wl_list_init(&listener->link);
}

bool text_input_initialize(struct hyper_server *server) {
	server->text_input_manager =
		wlr_text_input_manager_v3_create(server->wl_display);
	server->input_method_manager =
		wlr_input_method_manager_v2_create(server->wl_display);
	if (server->text_input_manager == NULL || server->input_method_manager == NULL) {
		return false;
	}
	struct hyper_input_relay *relay = calloc(1, sizeof(*relay));
	if (relay == NULL) {
		return false;
	}
	relay->server = server;
	wl_list_init(&relay->text_inputs);
	wl_list_init(&relay->popups);
	wl_list_init(&relay->keyboard_grab_destroy.link);
	relay->new_text_input.notify = new_text_input;
	wl_signal_add(&server->text_input_manager->events.new_text_input,
		&relay->new_text_input);
	relay->text_input_manager_destroy.notify = manager_destroyed;
	wl_signal_add(&server->text_input_manager->events.destroy,
		&relay->text_input_manager_destroy);
	relay->new_input_method.notify = new_input_method;
	wl_signal_add(&server->input_method_manager->events.new_input_method,
		&relay->new_input_method);
	relay->input_method_manager_destroy.notify = manager_destroyed;
	wl_signal_add(&server->input_method_manager->events.destroy,
		&relay->input_method_manager_destroy);
	server->input_relay = relay;
	return true;
}

void text_input_finish(struct hyper_server *server) {
	struct hyper_input_relay *relay = server->input_relay;
	if (relay == NULL) {
		return;
	}
	if (relay->new_text_input.link.next != &relay->new_text_input.link) {
		wl_list_remove(&relay->new_text_input.link);
	}
	if (relay->text_input_manager_destroy.link.next !=
			&relay->text_input_manager_destroy.link) {
		wl_list_remove(&relay->text_input_manager_destroy.link);
	}
	if (relay->new_input_method.link.next != &relay->new_input_method.link) {
		wl_list_remove(&relay->new_input_method.link);
	}
	if (relay->input_method_manager_destroy.link.next !=
			&relay->input_method_manager_destroy.link) {
		wl_list_remove(&relay->input_method_manager_destroy.link);
	}
	free(relay);
	server->input_relay = NULL;
}

void text_input_set_focus(struct hyper_server *server,
		struct wlr_surface *surface) {
	struct hyper_input_relay *relay = server->input_relay;
	if (relay == NULL) {
		return;
	}
	struct hyper_text_input *text_input;
	wl_list_for_each(text_input, &relay->text_inputs, link) {
		if (text_input->pending_surface != NULL &&
				text_input->pending_surface != surface) {
			set_pending_surface(text_input, NULL);
		}
		if (text_input->text_input->focused_surface != NULL &&
				text_input->text_input->focused_surface != surface) {
			if (text_input->text_input->current_enabled) {
				disable_text_input(text_input);
			}
			wlr_text_input_v3_send_leave(text_input->text_input);
		}
		if (surface != NULL &&
				wl_resource_get_client(text_input->text_input->resource) ==
				wl_resource_get_client(surface->resource) &&
				text_input->text_input->focused_surface != surface) {
			if (relay->input_method != NULL) {
				wlr_text_input_v3_send_enter(text_input->text_input, surface);
			} else {
				set_pending_surface(text_input, surface);
			}
		}
	}
	refresh_popups(relay);
}

struct wlr_input_method_keyboard_grab_v2 *text_input_keyboard_grab(
		struct hyper_server *server) {
	if (server->input_relay == NULL ||
			server->input_relay->input_method == NULL) {
		return NULL;
	}
	return server->input_relay->input_method->keyboard_grab;
}
