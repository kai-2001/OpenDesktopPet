extends Node

const ONLINE_BODY := "Microsoft Connect Test"

var port := 0
var other_port := 0
var portal_host := ""
var redirect_location := ""
var accepted_body := ""
var form_action := ""
var page_redirect := ""
var logged_in := false
var probe_count := 0
var page_count := 0
var other_host_requests := 0
var login_requests: Array[Dictionary] = []
var _token := ""
var _session := ""
var _server := TCPServer.new()
var _other_server := TCPServer.new()
var _clients: Array[Dictionary] = []


func start() -> bool:
	port = _listen(_server)
	other_port = _listen(_other_server)
	portal_host = "127.0.0.1:%d" % port
	redirect_location = "http://%s/php/uid.php?vsys=1&rule=24&url=http://probe" % portal_host
	return port != 0 and other_port != 0


func _listen(server: TCPServer) -> int:
	for candidate: int in range(49700, 49900):
		if server.listen(candidate, "127.0.0.1") == OK:
			return candidate
	return 0


func probe_url() -> String:
	return "http://%s/connecttest.txt" % portal_host


func other_host_url(path: String) -> String:
	return "http://127.0.0.1:%d%s" % [other_port, path]


func issued_token() -> String:
	return _token


func _exit_tree() -> void:
	_server.stop()
	_other_server.stop()


func _process(_delta: float) -> void:
	for server: TCPServer in [_server, _other_server]:
		while server.is_connection_available():
			_clients.append({"peer": server.take_connection(), "data": PackedByteArray()})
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
	var path := String(request.path)
	if String(request.headers.get("host", "")) != portal_host:
		other_host_requests += 1
	if path.begins_with("/connecttest.txt"):
		probe_count += 1
		if logged_in:
			return _response("200 OK", ONLINE_BODY)
		return _redirect(redirect_location)
	if path.begins_with("/php/uid.php") and request.method == "GET":
		page_count += 1
		if not page_redirect.is_empty() and String(request.headers.get("host", "")) == portal_host:
			return _redirect(page_redirect)
		_token = "t%d" % randi()
		_session = "s%d" % randi()
		var action := form_action if not form_action.is_empty() \
				else "/php/uid.php?vsys=1&amp;rule=24&amp;token=%s&amp;url=http://probe" % _token
		var page := "<html><body><form name=\"login\" method=\"post\" action=\"%s\">" % action \
				+ "<input name=\"user\"><input type=\"password\" name=\"passwd\"></form></body></html>"
		return _response("200 OK", page, "Set-Cookie: SESSID=%s; path=/; HttpOnly\r\n" % _session)
	if path.begins_with("/php/uid.php") and request.method == "POST":
		login_requests.append(request)
		logged_in = path.contains("token=" + _token + "&") \
				and String(request.headers.get("cookie", "")).contains("SESSID=" + _session) \
				and String(request.body) == accepted_body
		return _redirect("http://probe/")
	return _response("404 Not Found", "")


func _redirect(location: String) -> String:
	return "HTTP/1.1 302 Found\r\nLocation: %s\r\nContent-Length: 0\r\nConnection: close\r\n\r\n" % location


func _response(status: String, body: String, extra_headers := "") -> String:
	return "HTTP/1.1 %s\r\nContent-Type: text/html\r\n%sContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [
		status, extra_headers, body.to_utf8_buffer().size(), body
	]
