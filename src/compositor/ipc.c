/* Hyper compositor local control protocol, version 1. */
#define _GNU_SOURCE
#include "server.h"

#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <stddef.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>

static void ipc_disconnect(struct hyper_server *server) {
	if (server->ipc_client_source != NULL) {
		wl_event_source_remove(server->ipc_client_source);
		server->ipc_client_source = NULL;
	}
	if (server->ipc_client_fd >= 0) {
		close(server->ipc_client_fd);
		server->ipc_client_fd = -1;
	}
	server->ipc_buffer_size = 0;
}

static void json_escape(const char *input, char *output, size_t output_size) {
	if (output_size == 0) {
		return;
	}
	size_t written = 0;
	for (const unsigned char *cursor = (const unsigned char *)(input != NULL ? input : "");
			*cursor != '\0' && written + 2 < output_size; cursor++) {
		if (*cursor == '"' || *cursor == '\\') {
			output[written++] = '\\';
			output[written++] = (char)*cursor;
		} else if (*cursor >= 0x20) {
			output[written++] = (char)*cursor;
		}
	}
	output[written] = '\0';
}

static void ipc_send(struct hyper_server *server, const char *message) {
	if (server->ipc_client_fd < 0) {
		return;
	}
	size_t remaining = strlen(message);
	const char *cursor = message;
	while (remaining > 0) {
		ssize_t written = send(server->ipc_client_fd, cursor, remaining,
			MSG_NOSIGNAL);
		if (written < 0 && errno == EINTR) {
			continue;
		}
		if (written < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
			return;
		}
		if (written <= 0) {
			ipc_disconnect(server);
			return;
		}
		cursor += written;
		remaining -= (size_t)written;
	}
}

static void ipc_send_surface(struct hyper_toplevel *toplevel,
		const char *event) {
	char title[512];
	char application_id[80];
	json_escape(toplevel->xdg_toplevel->title, title, sizeof(title));
	json_escape(toplevel->application_id, application_id,
		sizeof(application_id));
	char message[768];
	snprintf(message, sizeof(message),
		"{\"version\":1,\"event\":\"%s\",\"surfaceId\":%" PRIu64 ","
		"\"applicationId\":\"%s\",\"title\":\"%s\",\"pid\":%ld}\n",
		event, toplevel->surface_id, application_id, title, (long)toplevel->pid);
	ipc_send(toplevel->server, message);
}

void ipc_surface_added(struct hyper_toplevel *toplevel) {
	if (!toplevel->is_shell) {
		ipc_send_surface(toplevel, "surface-added");
	}
}

void ipc_surface_removed(struct hyper_toplevel *toplevel) {
	if (!toplevel->is_shell) {
		ipc_send_surface(toplevel, "surface-removed");
	}
}

void ipc_surface_focused(struct hyper_toplevel *toplevel) {
	if (!toplevel->is_shell) {
		ipc_send_surface(toplevel, "surface-focused");
	}
}

void ipc_surface_updated(struct hyper_toplevel *toplevel) {
	if (!toplevel->is_shell) {
		ipc_send_surface(toplevel, "surface-updated");
	}
}

void ipc_launch_requested(struct hyper_server *server,
		const char *application_id) {
	char message[160];
	snprintf(message, sizeof(message),
		"{\"version\":1,\"event\":\"launch-requested\","
		"\"applicationId\":\"%s\"}\n", application_id);
	ipc_send(server, message);
}

static bool valid_application_id(const char *value) {
	const size_t length = strlen(value);
	if (length < 2 || length > 32 || value[0] < 'a' || value[0] > 'z') {
		return false;
	}
	for (size_t index = 1; index < length; index++) {
		if (!islower((unsigned char)value[index]) &&
				!isdigit((unsigned char)value[index]) && value[index] != '-') {
			return false;
		}
	}
	return true;
}

static bool command_value(const char *line, const char *key,
		char *output, size_t output_size) {
	char marker[64];
	snprintf(marker, sizeof(marker), "\"%s\":\"", key);
	const char *start = strstr(line, marker);
	if (start == NULL) {
		return false;
	}
	start += strlen(marker);
	const char *end = strchr(start, '"');
	if (end == NULL || (size_t)(end - start) >= output_size) {
		return false;
	}
	memcpy(output, start, (size_t)(end - start));
	output[end - start] = '\0';
	return true;
}

static void ipc_handle_command(struct hyper_server *server, const char *line) {
	if (strstr(line, "\"version\":1") == NULL) {
		return;
	}
	char command[16];
	char application_id[33];
	if (!command_value(line, "command", command, sizeof(command)) ||
			!command_value(line, "applicationId", application_id,
				sizeof(application_id)) || !valid_application_id(application_id)) {
		return;
	}

	struct hyper_toplevel *toplevel;
	wl_list_for_each(toplevel, &server->toplevels, link) {
		if (strcmp(toplevel->application_id, application_id) != 0) {
			continue;
		}
		if (strcmp(command, "activate") == 0) {
			focus_toplevel(toplevel);
		} else if (strcmp(command, "close") == 0) {
			wlr_xdg_toplevel_send_close(toplevel->xdg_toplevel);
		}
		return;
	}
}

static int ipc_client_ready(int fd, uint32_t mask, void *data) {
	struct hyper_server *server = data;
	if (mask & (WL_EVENT_HANGUP | WL_EVENT_ERROR)) {
		ipc_disconnect(server);
		return 0;
	}

	char incoming[1024];
	ssize_t count = recv(fd, incoming, sizeof(incoming), 0);
	if (count <= 0) {
		ipc_disconnect(server);
		return 0;
	}
	if (server->ipc_buffer_size + (size_t)count >= sizeof(server->ipc_buffer)) {
		ipc_disconnect(server);
		return 0;
	}
	memcpy(server->ipc_buffer + server->ipc_buffer_size, incoming, (size_t)count);
	server->ipc_buffer_size += (size_t)count;
	server->ipc_buffer[server->ipc_buffer_size] = '\0';

	char *line;
	while ((line = strchr(server->ipc_buffer, '\n')) != NULL) {
		*line = '\0';
		ipc_handle_command(server, server->ipc_buffer);
		size_t consumed = (size_t)(line - server->ipc_buffer) + 1;
		memmove(server->ipc_buffer, server->ipc_buffer + consumed,
			server->ipc_buffer_size - consumed);
		server->ipc_buffer_size -= consumed;
		server->ipc_buffer[server->ipc_buffer_size] = '\0';
	}
	return 0;
}

static int ipc_server_ready(int fd, uint32_t mask, void *data) {
	(void)mask;
	struct hyper_server *server = data;
	int client = accept4(fd, NULL, NULL, SOCK_NONBLOCK | SOCK_CLOEXEC);
	if (client < 0) {
		return 0;
	}
	struct ucred credentials;
	socklen_t credentials_size = sizeof(credentials);
	if (getsockopt(client, SOL_SOCKET, SO_PEERCRED, &credentials,
			&credentials_size) != 0 || credentials.uid != getuid() ||
			server->shell_pid <= 0 || credentials.pid != server->shell_pid) {
		wlr_log(WLR_ERROR,
			"rejected unauthorized Hyper compositor IPC client");
		close(client);
		return 0;
	}
	ipc_disconnect(server);
	server->ipc_client_fd = client;
	server->ipc_client_source = wl_event_loop_add_fd(
		wl_display_get_event_loop(server->wl_display), client,
		WL_EVENT_READABLE, ipc_client_ready, server);
	ipc_send(server, "{\"version\":1,\"event\":\"connected\"}\n");
	struct hyper_toplevel *toplevel;
	wl_list_for_each(toplevel, &server->toplevels, link) {
		if (!toplevel->is_shell) {
			ipc_send_surface(toplevel, "surface-added");
		}
	}
	return 0;
}

bool ipc_initialize(struct hyper_server *server) {
	server->ipc_server_fd = -1;
	server->ipc_client_fd = -1;
	server->ipc_owns_socket = false;
	const char *runtime_dir = getenv("XDG_RUNTIME_DIR");
	if (runtime_dir == NULL) {
		return false;
	}
	char path[sizeof(((struct sockaddr_un *)0)->sun_path)];
	if (snprintf(path, sizeof(path), "%s/hyper-shell-ipc-v1.sock",
			runtime_dir) >= (int)sizeof(path)) {
		return false;
	}
	server->ipc_server_fd = socket(AF_UNIX,
		SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
	if (server->ipc_server_fd < 0) {
		return false;
	}
	struct sockaddr_un address = { .sun_family = AF_UNIX };
	memcpy(address.sun_path, path, strlen(path) + 1);
	if (bind(server->ipc_server_fd, (struct sockaddr *)&address,
			sizeof(address)) != 0) {
		if (errno != EADDRINUSE) {
			ipc_finish(server);
			return false;
		}
		int probe = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
		const bool active = probe >= 0 && connect(probe,
			(struct sockaddr *)&address, sizeof(address)) == 0;
		if (probe >= 0) {
			close(probe);
		}
		if (active || unlink(path) != 0 ||
				bind(server->ipc_server_fd, (struct sockaddr *)&address,
					sizeof(address)) != 0) {
			ipc_finish(server);
			return false;
		}
	}
	server->ipc_owns_socket = true;
	if (chmod(path, 0600) != 0 ||
			listen(server->ipc_server_fd, 1) != 0) {
		ipc_finish(server);
		return false;
	}
	server->ipc_server_source = wl_event_loop_add_fd(
		wl_display_get_event_loop(server->wl_display), server->ipc_server_fd,
		WL_EVENT_READABLE, ipc_server_ready, server);
	return server->ipc_server_source != NULL;
}

void ipc_finish(struct hyper_server *server) {
	ipc_disconnect(server);
	if (server->ipc_server_source != NULL) {
		wl_event_source_remove(server->ipc_server_source);
		server->ipc_server_source = NULL;
	}
	if (server->ipc_server_fd >= 0) {
		close(server->ipc_server_fd);
		server->ipc_server_fd = -1;
	}
	const char *runtime_dir = getenv("XDG_RUNTIME_DIR");
	if (server->ipc_owns_socket && runtime_dir != NULL) {
		char path[sizeof(((struct sockaddr_un *)0)->sun_path)];
		if (snprintf(path, sizeof(path), "%s/hyper-shell-ipc-v1.sock",
				runtime_dir) < (int)sizeof(path)) {
			unlink(path);
		}
	}
	server->ipc_owns_socket = false;
}
