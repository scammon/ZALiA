/// Net_send_msg(argument0, argument1, argument2)
// argument0: destination socket id
// argument1: message type byte (Net.msg_HELLO, Net.msg_ACK, ...)
// argument2: string payload (optional, pass "" if unused)
//
// Generic packet sender shared by host and client. Wire format is a single
// type byte followed by a length-prefixed string, kept intentionally simple
// since Phase 1 only needs to prove the transport works.

var _socket  = argument0;
var _msgType = argument1;
var _payload = argument2;

var _buf = buffer_create(1, buffer_grow, 1);
buffer_write(_buf, buffer_u8, _msgType);
buffer_write(_buf, buffer_string, _payload);
network_send_packet(_socket, _buf, buffer_tell(_buf));
buffer_delete(_buf);
