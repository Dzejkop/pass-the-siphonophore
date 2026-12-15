extends RefCounted
## Local WebSocket switch. Only the text control channel is parsed here.
## Binary payloads belong to the game and are never deserialized by the relay.

const MAX_PLAYERS := 6
const ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ"
const HANDSHAKE_MS := 8000
const MAX_FRAME := 256 * 1024
const MAX_INPUT := 8192


class Connection:
	var socket := WebSocketPeer.new()
	var created := Time.get_ticks_msec()
	var closing := 0
	var id := 0
	var code := ""


class Room:
	var version: String
	var next_id := 2
	var host: Connection
	var guests: Array[Connection] = []


var server := TCPServer.new()
var _connections: Array[Connection] = []
var _rooms := {}


static func accepts_bind(address: String) -> bool:
	if address == "127.0.0.1":
		return true
	# Only canonical, four-part decimal IPv4 literals. Avoid hostnames, aliases
	# and alternate number formats that a resolver could interpret differently.
	var octets := address.split(".")
	if octets.size() != 4:
		return false
	for part in octets:
		if part.is_empty() or part.length() > 3:
			return false
		var value := part.to_int()
		if value < 0 or value > 255 or str(value) != part:
			return false
	var second := octets[1].to_int()
	return (octets[0] == "10" or (octets[0] == "192" and second == 168)
		or (octets[0] == "172" and second >= 16 and second <= 31))


func listen(port: int, address: String = "127.0.0.1") -> Error:
	if not accepts_bind(address):
		return ERR_INVALID_PARAMETER
	return server.listen(port, address)


func poll() -> void:
	if server.is_connection_available():
		var tcp := server.take_connection()
		tcp.set_no_delay(true)
		var peer := Connection.new()
		peer.socket.inbound_buffer_size = MAX_FRAME * 2
		peer.socket.outbound_buffer_size = MAX_FRAME * 2
		if _connections.size() < 64 and peer.socket.accept_stream(tcp) == OK:
			_connections.push_back(peer)

	var now := Time.get_ticks_msec()
	# Traverse backwards so closed sockets can be removed safely.
	for i in range(_connections.size() - 1, -1, -1):
		var peer := _connections[i]
		var ws := peer.socket
		ws.poll()
		if peer.closing > 0:
			if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED or now - peer.closing > 1500:
				_connections.remove_at(i)
			continue
		if ws.get_ready_state() >= WebSocketPeer.STATE_CLOSING:
			_drop(peer, "Disconnected")
			continue
		if peer.id == 0 and now - peer.created > HANDSHAKE_MS:
			_drop(peer, "Handshake timed out")
			continue
		if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			for _n in range(mini(64, ws.get_available_packet_count())):
				var data := ws.get_packet()
				if peer.id == 0 and ws.was_string_packet() and data.size() <= 128:
					_register(peer, data.get_string_from_utf8())
				elif peer.id > 0 and not ws.was_string_packet() and data.size() <= MAX_FRAME:
					_forward(peer, data)
				else:
					_drop(peer, "Invalid message")
				if peer.closing > 0:
					break


func _register(peer: Connection, request: String) -> void:
	var parts := request.split(" ", false)
	if parts.size() < 2 or not parts[1].is_valid_identifier():
		_drop(peer, "Invalid handshake")
		return
	var room: Room
	if parts[0] == "HOST" and parts.size() == 2:
		room = Room.new()
		room.host = peer
		room.version = parts[1]
		peer.id = 1
		peer.code = _new_code()
		_rooms[peer.code] = room
	elif parts[0] == "JOIN" and parts.size() == 3:
		room = _rooms.get(parts[2])
		if room == null:
			_drop(peer, "Room not found")
			return
		if room.version != parts[1]:
			_drop(peer, "Different game build")
			return
		if room.guests.size() >= MAX_PLAYERS - 1:
			_drop(peer, "Room is full")
			return
		peer.id = room.next_id
		room.next_id += 1
		peer.code = parts[2]
		room.guests.push_back(peer)
		room.host.socket.send_text("JOIN %d" % peer.id)
	else:
		_drop(peer, "Invalid handshake")
		return
	peer.socket.send_text("ROOM %s %d" % [peer.code, peer.id])


func _forward(peer: Connection, data: PackedByteArray) -> void:
	var room: Room = _rooms[peer.code]
	if peer == room.host:
		# The next snapshot replaces the previous one. Never queue a long backlog.
		for guest in room.guests:
			if guest.socket.get_current_outbound_buffered_amount() < MAX_FRAME:
				guest.socket.put_packet(data)
	elif data.size() <= MAX_INPUT:
		# Assign the sender ID at the relay so one guest can't control another.
		var frame := PackedByteArray()
		frame.resize(4)
		frame.encode_u32(0, peer.id)
		frame.append_array(data)
		room.host.socket.put_packet(frame)
	else:
		_drop(peer, "Input too large")


func _drop(peer: Connection, reason: String) -> void:
	if peer.closing > 0:
		return
	peer.closing = Time.get_ticks_msec() + 1
	if peer.socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		peer.socket.close(4000, reason)
	var room: Room = _rooms.get(peer.code)
	if room == null:
		return
	if peer == room.host:
		_rooms.erase(peer.code)
		for guest in room.guests:
			_drop(guest, "Host left the room")
	else:
		room.guests.erase(peer)
		if room.host.socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
			room.host.socket.send_text("LEFT %d" % peer.id)


func _new_code() -> String:
	var result := ""
	while result.is_empty() or _rooms.has(result):
		result = ""
		for _n in 5:
			result += ALPHABET[randi() % ALPHABET.length()]
	return result
