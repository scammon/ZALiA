/// Net_async()
// Called from the Net object's Async - Networking event
// (eventtype="7" enumb="68"). Handles the Phase 1 hello/ack handshake only -
// no gameplay state yet (that's Phase 2+). The client's own HELLO is sent
// synchronously from Net_join.gml (network_connect() blocks by default in
// GM:S 1.4), so this only needs to react to the host's ACK, plus connects/
// disconnects on the host side.

var _type = async_load[? "type"];

switch (_type)
{
    // -- someone connected to our listen socket (host only) --
    case network_type_connect:
    {
        var _clientSocket = async_load[? "id"];
        ds_list_add(client_sockets, _clientSocket);
        Net_set_status("Player connected (" + string(ds_list_size(client_sockets)) + " joined).");
        break;
    }

    // -- a packet arrived --
    case network_type_data:
    {
        var _fromSocket = async_load[? "id"];
        var _buf        = async_load[? "buffer"];
        var _msgType    = buffer_read(_buf, buffer_u8);
        var _payload    = buffer_read(_buf, buffer_string);

        if (_msgType == msg_HELLO && role == role_HOST)
        {
            Net_send_msg(_fromSocket, msg_ACK, "");
        }
        else if (_msgType == msg_ACK && role == role_CLIENT)
        {
            is_connected = true;
            Net_set_status("Connected to host.");
        }
        break;
    }

    // -- someone dropped (host or client side) --
    case network_type_disconnect:
    {
        var _droppedSocket = async_load[? "id"];

        if (role == role_HOST)
        {
            var _idx = ds_list_find_index(client_sockets, _droppedSocket);
            if (_idx >= 0) ds_list_delete(client_sockets, _idx);
            Net_set_status("Player disconnected (" + string(ds_list_size(client_sockets)) + " joined).");
        }
        else if (role == role_CLIENT)
        {
            is_connected = false;
            socket       = noone;
            role         = role_NONE;
            Net_set_status("Lost connection to host.");
        }
        break;
    }
}
