extends Node

const ONLINE_BODY := "Microsoft Connect Test"

var port := 0
var portal_host := ""
var redirect_location := ""
var accepted_body := ""
var logged_in := false
var probe_count := 0
var login_requests: Array[Dictionary] = []
var _server := TCPServer.new()
var _clients: Array[Dictionary] = []


func start() -> bool:
	for candidate: int in range(49700, 49800):
		if _server.listen(candidate, "127.0.0.1") == OK:
			port = candidate
			portal_host = "127.0.0.1:%d" % port
			redirect_location = "http://%s/login?from=probe" % portal_host
			return true
	return false


func probe_url() -> String:
	return "http://%s/connecttest.txt" % portal_host


func login_url() -> String:
	return "http://%s/login" % portal_host


func _exit_tree() -> void:
	_server.stop()


func _process(_delta: float) -> void:
	while _server.is_connection_available():
		_clients.append({"peer": _server.take_connection(), "data": PackedByteArray()})
	for client: Dictionary in _clients.duplicate():
		var peer := client.peer as StreamPeerTCP
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_clients.erase(client)
			continue
		var available := peer.get_available_bytes()
		if available > 0:
			client.data.append_array(peer.get_data(available)[1])
		var request := _parse(client.data)
		if request.is_empty():
			continue
		peer.put_data(_respond(request).to_utf8_buffer())
		peer.disconnect_from_host()
		_clients.erase(client)


func _parse(data: PackedByteArray) -> Dictionary:
	var text := data.get_string_from_utf8()
	var header_end := text.find("\r\n\r\n")
	if header_end == -1:
		return {}
	var lines := text.substr(0, header_end).split("\r\n")
	var headers := {}
	for line: String in lines.slice(1):
		headers[line.get_slice(":", 0).strip_edges().to_lower()] = line.substr(line.find(":") + 1).strip_edges()
	var body := text.substr(header_end + 4)
	if body.to_utf8_buffer().size() < int(headers.get("content-length", "0")):
		return {}
	return {
		"method": lines[0].get_slice(" ", 0),
		"path": lines[0].get_slice(" ", 1),
		"headers": headers,
		"body": body,
	}


func _respond(request: Dictionary) -> String:
	if String(request.path).begins_with("/connecttest.txt"):
		probe_count += 1
		if logged_in:
			return _response("200 OK", ONLINE_BODY)
		return "HTTP/1.1 302 Found\r\nLocation: %s\r\nContent-Length: 0\r\nConnection: close\r\n\r\n" % redirect_location
	if String(request.path) == "/login" and request.method == "POST":
		login_requests.append(request)
		logged_in = String(request.body) == accepted_body
		return _response("200 OK", "<html>ok</html>")
	return _response("404 Not Found", "")


func _response(status: String, body: String) -> String:
	return "HTTP/1.1 %s\r\nContent-Type: text/plain\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [
		status, body.to_utf8_buffer().size(), body
	]
