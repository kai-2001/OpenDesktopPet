extends SceneTree

const PortalRulesScript = preload("res://extensions/network_login/portal_rules.gd")
const NetworkLoginScript = preload("res://extensions/network_login/main.gd")
const FakeCaptivePortalScript = preload("res://tests/fake_captive_portal.gd")
const ExtensionManifestScript = preload("res://scripts/extension_manifest.gd")

const MANIFEST_PATH := "res://extensions/network_login/extension.json"
const LOG_PATH := "user://test_runs/network_login_extension_test.log"
const USERNAME := "nurse01"
const PASSWORD := "p&ss=word 密"

var _failures := 0


class FakeContext:
	extends RefCounted

	var extension_id := "network_login"
	var settings := {}
	var secrets := {}
	var speech: Array[String] = []

	func say(text: String) -> void:
		speech.append(text)

	func get_setting(key: String, default_value: Variant = null) -> Variant:
		return settings.get(key, default_value)

	func read_secret(key: String) -> String:
		return String(secrets.get(key, ""))


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LOG_PATH.get_base_dir()))
	_check_manifest()
	_check_host_matching()
	_check_probe_classification()
	_check_settings_problems()
	_check_form_body()
	_check_login_page_reading()
	_check_backoff()
	await _check_logs_in_when_the_portal_redirects()
	await _check_wrong_password_backs_off_and_tells_once()
	await _check_other_portal_gets_no_credentials()
	await _check_login_page_off_host_gets_no_credentials()
	await _check_incomplete_settings_send_nothing()
	await _check_deactivate_stops_probing()
	_check_log_has_no_password()
	if _failures == 0:
		print("NETWORK_LOGIN_EXTENSION_TEST_OK")
		quit(0)
	else:
		quit(1)


func _check_manifest() -> void:
	var result := ExtensionManifestScript.parse(FileAccess.get_file_as_bytes(MANIFEST_PATH), "0.16.0")
	_assert_true(result.ok, "the shipped manifest is valid: " + String(result.get("error", "")))
	var keys: Array[String] = []
	for field: Dictionary in ExtensionManifestScript.settings_of(result.get("manifest", {})):
		keys.append(String(field.key))
	_assert_equal(keys, ["portal_host", "form_fields", "username", "password"] as Array[String], "the manifest declares the settings the extension reads")


func _check_host_matching() -> void:
	var cases := {
		"http://login.hospital.test/auth": true,
		"https://LOGIN.hospital.test:8443/auth?x=1": true,
		"http://login.hospital.test.evil.test/auth": false,
		"http://evil.test/?login.hospital.test": false,
		"http://login.hospital.test@evil.test/": false,
		"http://evil.test\\@login.hospital.test/": false,
		"ftp://login.hospital.test/": false,
		"": false,
	}
	for url: String in cases:
		_assert_equal(PortalRulesScript.url_is_on_host(url, "login.hospital.test"), cases[url], "host match for " + url)
	_assert_true(PortalRulesScript.url_is_on_host("http://10.0.0.1:8080/x", "10.0.0.1:8080"), "a host with a port matches the same port")
	_assert_true(not PortalRulesScript.url_is_on_host("http://10.0.0.1:9090/x", "10.0.0.1:8080"), "a host with a port rejects another port")


func _check_probe_classification() -> void:
	var host := "login.hospital.test"
	var redirect := HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED
	var success := HTTPRequest.RESULT_SUCCESS
	var cases := [
		[success, 200, [], "Microsoft Connect Test\n", PortalRulesScript.ONLINE, "the expected text means online"],
		[redirect, 302, ["Location: http://login.hospital.test/p"], "", PortalRulesScript.PORTAL, "a redirect to the portal"],
		[redirect, 302, ["Location: http://cafe-wifi.test/p"], "", PortalRulesScript.OTHER_PORTAL, "a redirect elsewhere"],
		[success, 200, [], "<meta http-equiv=refresh content='0;url=http://login.hospital.test/p'>", PortalRulesScript.PORTAL, "a page sending the browser to the portal"],
		[success, 200, [], "<a href='http://login.hospital.test.evil.test/'>", PortalRulesScript.OTHER_PORTAL, "a page naming a look-alike host"],
		[success, 200, [], "<html>sign in</html>", PortalRulesScript.OTHER_PORTAL, "an unknown page"],
		[HTTPRequest.RESULT_CANT_CONNECT, 0, [], "", PortalRulesScript.OFFLINE, "no connection"],
	]
	for case: Array in cases:
		_assert_equal(
			PortalRulesScript.classify_probe(case[0], case[1], PackedStringArray(case[2]), case[3], host),
			case[4],
			"probe: " + String(case[5])
		)


func _check_settings_problems() -> void:
	var good := _settings("login.hospital.test")
	good.password = PASSWORD
	_assert_equal(PortalRulesScript.settings_problem(good), "", "complete settings have no problem")
	var bad := {
		"portal_host": "https://login.hospital.test/",
		"form_fields": "user={username}",
		"password": "",
	}
	for key: String in bad:
		var settings := good.duplicate()
		settings[key] = bad[key]
		_assert_true(not PortalRulesScript.settings_problem(settings).is_empty(), "a problem is found in " + key)


func _check_form_body() -> void:
	_assert_equal(
		PortalRulesScript.form_body("user={username}&pass={password}&submit=Login", USERNAME, PASSWORD),
		"user=nurse01&pass=p%26ss%3Dword%20%E5%AF%86&submit=Login",
		"credentials are form-encoded"
	)
	_assert_equal(
		PortalRulesScript.form_body("user={username}&pass={password}&submit=%E7%99%BB%E5%85%A5", "a", "b"),
		"user=a&pass=b&submit=%E7%99%BB%E5%85%A5",
		"fields copied already encoded are not encoded twice"
	)


func _check_login_page_reading() -> void:
	var page := "https://fw.hospital.test:6082/php/uid.php?vsys=1&rule=24&url=x"
	var cases := {
		"<form name='a' method='post' action=\"/php/uid.php?vsys=1&amp;rule=24&amp;token=AB%3D&amp;url=x\">":
			"https://fw.hospital.test:6082/php/uid.php?vsys=1&rule=24&token=AB%3D&url=x",
		"<FORM METHOD=POST ACTION=login.php>": "https://fw.hospital.test:6082/php/login.php",
		"<form action='https://fw.hospital.test:6082/a'>": "https://fw.hospital.test:6082/a",
		"<form method='post'>": page,
		"<p>no form</p>": "",
	}
	for html: String in cases:
		_assert_equal(PortalRulesScript.form_action_url(html, page), cases[html], "form action of " + html)
	_assert_equal(PortalRulesScript.resolve_url(page, "//other.test/x"), "https://other.test/x", "a scheme-relative action keeps the scheme")
	var cookies := PortalRulesScript.cookies_from(PackedStringArray([
		"Set-Cookie: SESSID=abc=; path=/; HttpOnly", "Content-Type: text/html", "set-cookie: lang=zh",
	]))
	_assert_equal(PortalRulesScript.cookie_header(cookies), "SESSID=abc=; lang=zh", "cookies are sent back as name=value pairs")
	_assert_equal(PortalRulesScript.origin_of(page), "https://fw.hospital.test:6082", "the origin is scheme and host")
	_assert_equal(
		PortalRulesScript.portal_page_url(PackedStringArray(), "<script>location='https://fw.hospital.test:6082/p?a=1&amp;b=2'</script>", "fw.hospital.test:6082"),
		"https://fw.hospital.test:6082/p?a=1&b=2",
		"a portal page named in the probe body is found"
	)


func _check_backoff() -> void:
	var waits: Array[float] = []
	for failures: int in [1, 2, 3, 10]:
		waits.append(PortalRulesScript.backoff_seconds(failures, 60.0))
	_assert_equal(waits, [60.0, 120.0, 240.0, 1800.0] as Array[float], "retries wait longer and stop growing at 30 minutes")


func _check_logs_in_when_the_portal_redirects() -> void:
	var portal := _start_portal()
	var run := _start_extension(portal, _settings(portal.portal_host))
	await _wait_until(func() -> bool: return not run.context.speech.is_empty(), 5.0)
	_assert_equal(portal.page_count, 1, "the login page is opened first")
	_assert_equal(portal.login_requests.size(), 1, "one login is sent")
	if portal.login_requests.size() == 1:
		var login: Dictionary = portal.login_requests[0]
		_assert_true(String(login.path).contains("token=" + portal.issued_token() + "&"), "the login uses the page's fresh token")
		_assert_true(String(login.headers.get("cookie", "")).contains("SESSID="), "the login carries the page's session cookie")
		_assert_equal(login.headers.get("origin"), "http://" + portal.portal_host, "the login names the portal as its origin")
		_assert_equal(login.body, portal.accepted_body, "the login sends the filled-in form")
		_assert_equal(login.headers.get("content-type"), "application/x-www-form-urlencoded", "the login is a form post")
	_assert_equal(run.context.speech, [NetworkLoginScript.SUCCESS_MESSAGE] as Array[String], "the pet says the network is back")
	await _stop(run, portal)


func _check_wrong_password_backs_off_and_tells_once() -> void:
	var portal := _start_portal()
	portal.accepted_body = "never"
	var run := _start_extension(portal, _settings(portal.portal_host))
	await _wait_until(func() -> bool: return portal.login_requests.size() >= 4, 8.0)
	_assert_true(portal.login_requests.size() >= 4, "logging in is retried")
	_assert_equal(run.context.speech, [NetworkLoginScript.FAILURE_MESSAGE] as Array[String], "the pet reports the failure once")
	_assert_true(run.extension._timer.wait_time >= run.extension.backoff_base_seconds * 4.0, "retries wait longer each time")
	await _stop(run, portal)


func _check_other_portal_gets_no_credentials() -> void:
	var portal := _start_portal()
	portal.redirect_location = portal.other_host_url("/php/uid.php?vsys=1&rule=24&url=x")
	var run := _start_extension(portal, _settings(portal.portal_host))
	await _wait_until(func() -> bool: return portal.probe_count >= 3, 5.0)
	_assert_true(portal.probe_count >= 3, "the network keeps being checked")
	_assert_equal(portal.page_count, 0, "another portal's login page is not even opened")
	_assert_equal(portal.login_requests.size(), 0, "credentials are not sent to another portal")
	_assert_equal(run.context.speech.size(), 0, "another portal is not announced")
	await _stop(run, portal)


func _check_login_page_off_host_gets_no_credentials() -> void:
	var portal := _start_portal()
	portal.form_action = portal.other_host_url("/php/uid.php?vsys=1&rule=24&token=x&url=x")
	var run := _start_extension(portal, _settings(portal.portal_host))
	await _wait_until(func() -> bool: return portal.page_count >= 2, 5.0)
	_assert_equal(portal.login_requests.size(), 0, "a form posting to another host gets no credentials")
	await _stop(run, portal)
	portal = _start_portal()
	portal.page_redirect = portal.other_host_url("/php/uid.php?vsys=1&rule=24&url=x")
	run = _start_extension(portal, _settings(portal.portal_host))
	await _wait_until(func() -> bool: return portal.page_count >= 2, 5.0)
	_assert_true(portal.page_count >= 2, "a login page that leaves the portal is tried again later")
	_assert_equal(portal.login_requests.size(), 0, "a login page redirecting elsewhere gets no credentials")
	_assert_equal(portal.other_host_requests, 0, "a login page redirect to another host is not followed")
	await _stop(run, portal)


func _check_incomplete_settings_send_nothing() -> void:
	var portal := _start_portal()
	var settings := _settings(portal.portal_host)
	var run := _start_extension(portal, settings, "")
	await _wait_until(func() -> bool: return portal.probe_count >= 3, 5.0)
	_assert_equal(portal.login_requests.size(), 0, "nothing is sent without a password")
	_assert_equal(run.context.speech.size(), 1, "missing settings are mentioned once")
	if run.context.speech.size() == 1:
		_assert_true(run.context.speech[0].contains("密碼"), "the notice says what is missing")
	run.context.secrets.password = PASSWORD
	run.extension.settings_changed()
	await _wait_until(func() -> bool: return portal.logged_in, 5.0)
	_assert_true(portal.logged_in, "saving the missing password logs in right away")
	await _stop(run, portal)


func _check_deactivate_stops_probing() -> void:
	var portal := _start_portal()
	portal.logged_in = true
	var run := _start_extension(portal, _settings(portal.portal_host))
	await _wait_until(func() -> bool: return portal.probe_count >= 2, 5.0)
	run.extension.deactivate()
	var probes := portal.probe_count
	await create_timer(1.0).timeout
	_assert_equal(portal.probe_count, probes, "a deactivated extension stops checking")
	await _stop(run, portal)


func _check_log_has_no_password() -> void:
	var log_text := FileAccess.get_file_as_string(LOG_PATH)
	_assert_true(log_text.contains("sending the login form"), "the log records what happened")
	_assert_true(not log_text.contains(PASSWORD) and not log_text.contains(PASSWORD.uri_encode()), "the log never holds the password")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(LOG_PATH))


func _start_portal() -> FakeCaptivePortalScript:
	var portal = FakeCaptivePortalScript.new()
	root.add_child(portal)
	_assert_true(portal.start(), "the fake portal listens")
	portal.accepted_body = PortalRulesScript.form_body(
		"inputStr=&escapeUser={username}&preauthid=&user={username}&passwd={password}&ok=Login", USERNAME, PASSWORD
	)
	return portal


func _start_extension(portal: FakeCaptivePortalScript, settings: Dictionary, password := PASSWORD) -> Dictionary:
	var context := FakeContext.new()
	context.settings = settings
	context.secrets = {"password": password}
	var extension = NetworkLoginScript.new()
	extension.probe_url = portal.probe_url()
	extension.first_probe_delay = 0.05
	extension.probe_interval = 0.2
	extension.verify_delay = 0.1
	extension.backoff_base_seconds = 0.1
	extension.log_path = LOG_PATH
	root.add_child(extension)
	extension.activate(context)
	return {"context": context, "extension": extension}


func _stop(run: Dictionary, portal: FakeCaptivePortalScript) -> void:
	run.extension.deactivate()
	run.extension.queue_free()
	portal.queue_free()
	await process_frame


func _settings(portal_host: String) -> Dictionary:
	return {
		"portal_host": portal_host,
		"form_fields": "inputStr=&escapeUser={username}&preauthid=&user={username}&passwd={password}&ok=Login",
		"username": USERNAME,
	}


func _wait_until(condition: Callable, seconds: float) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await process_frame


func _assert_true(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _assert_equal(actual, expected, message: String) -> void:
	if actual != expected:
		_failures += 1
		push_error("%s: expected %s, got %s" % [message, str(expected), str(actual)])
