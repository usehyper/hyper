/*
 * Hyper compositor XDG decoration policy.
 * New code; not derived from TinyWL.
 */
#include "server.h"

static void decoration_request_mode(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_decoration *decoration =
		wl_container_of(listener, decoration, request_mode);
	if (decoration->decoration->toplevel->base->initialized) {
		wlr_xdg_toplevel_decoration_v1_set_mode(decoration->decoration,
			WLR_XDG_TOPLEVEL_DECORATION_V1_MODE_SERVER_SIDE);
	}
}

static void decoration_destroy(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_decoration *decoration =
		wl_container_of(listener, decoration, destroy);
	if (decoration->toplevel != NULL) {
		decoration->toplevel->decoration = NULL;
		decoration->toplevel->decoration_state = NULL;
	}
	wl_list_remove(&decoration->request_mode.link);
	wl_list_remove(&decoration->destroy.link);
	free(decoration);
}

void server_new_toplevel_decoration(struct wl_listener *listener, void *data) {
	(void)listener;
	struct wlr_xdg_toplevel_decoration_v1 *wlr_decoration = data;
	struct hyper_decoration *decoration = calloc(1, sizeof(*decoration));
	if (decoration == NULL) {
		return;
	}
	decoration->decoration = wlr_decoration;
	decoration->toplevel = wlr_decoration->toplevel->base->surface->data;
	if (decoration->toplevel != NULL) {
		decoration->toplevel->decoration = wlr_decoration;
		decoration->toplevel->decoration_state = decoration;
	}
	decoration->request_mode.notify = decoration_request_mode;
	wl_signal_add(&wlr_decoration->events.request_mode,
		&decoration->request_mode);
	decoration->destroy.notify = decoration_destroy;
	wl_signal_add(&wlr_decoration->events.destroy, &decoration->destroy);
}
