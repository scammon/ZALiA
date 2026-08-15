/// Net_host_start()
// Starts hosting a co-op session: opens a TCP listen socket that other
// players can connect to. Debug-triggered for now (Net_step.gml) - a real
// menu entry comes later once the transport is proven out.
// Called from Net's own Step event, so self is already the Net instance.

if (role != role_NONE)
{
    Net_set_status("Already hosting/connected - restart the game to change roles.");
    exit;
}

server_socket = network_create_server(network_socket_tcp, port, 4);

if (server_socket < 0)
{
    Net_set_status("Failed to host on port " + string(port) + ".");
    exit;
}

role = role_HOST;
Net_set_status("Hosting on port " + string(port) + " - waiting for players...");
