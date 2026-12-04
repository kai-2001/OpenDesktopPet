class_name PetState
extends Node

const PetClockScript = preload("res://scripts/pet_clock.gd")
const PetStateRepositoryScript = preload("res://scripts/pet_state_repository.gd")
const PetVisualScaleScript = preload("res://scripts/pet_visual_scale.gd")

signal changed(snapshot: Dictionary)
signal message_requested(key: String, fallback: String)
signal action_requested(action: String, request_id: int)
signal wish_started(action: String)
signal action_result_available(request_id: int)
signal sleep_started
signal sleep_ended(reason: String)

const SECONDS_PER_DAY := 86400.0
const DEFAULT_SAVE_PATH := "user://profiles/default/save_v2.json"
const SAVE_VERSION := 2
const DECAY_INTERVAL_SECONDS := 600
const COMPANION_CHECK_INTERVAL_SECONDS := 600
const PET_REWARD_COOLDOWN_SECONDS := 600
const WISH_DURATION_SECONDS := 900
const FIRST_WISH_MIN_SECONDS := 30
const FIRST_WISH_MAX_SECONDS := 60
const WISH_MIN_SECONDS := 1200
const WISH_MAX_SECONDS := 2400
const MAX_DECAY_CATCH_UP_INTERVALS := 48
const HUNGER_DECAY_PER_INTERVAL := 0.36
const THIRST_DECAY_PER_INTERVAL := 0.75
const ENERGY_DECAY_PER_INTERVAL := 0.6
const CRITICAL_NEED_BELOW := 20.0
const POOR_NEED_BELOW := 50.0
const MOOD_DECAY_WHEN_CRITICAL := 1.0
const MOOD_DECAY_WHEN_POOR := 0.5
const STAT_MAX := 100.0
const AFFECTION_MAX := 100
const XP_PER_LEVEL_STEP := 20
const LEVEL_UP_MOOD := 12.0
const PET_REWARD_MOOD := 10.0
const PET_COOLDOWN_MOOD := 1.0
const CARE_MOOD := 3.0
const CARE_XP := 1
const SLEEP_RECOVERY_INTERVAL_SECONDS := 3.0
const SLEEP_ENERGY_PER_TICK := 2.0
const SLEEP_XP_REQUIRES_ENERGY_BELOW := 70.0
const FEED_COST := 3
const WATER_COST := 1
const FEED_AMOUNT := 20.0
const WATER_AMOUNT := 25.0
const WORK_ENERGY_COST := 20.0
const WORK_HUNGER_COST := 10.0
const WORK_THIRST_COST := 15.0
const WORK_MIN_ENERGY := WORK_ENERGY_COST
const WORK_MIN_HUNGER := WORK_HUNGER_COST
const WORK_MIN_THIRST := WORK_THIRST_COST
const WORK_XP := 5
const WORK_MIN_COINS := 8
const WORK_MAX_COINS := 12
const WORK_EFFICIENCY_ENERGY_WEIGHT := 0.6
const WORK_EFFICIENCY_MOOD_WEIGHT := 0.4
const EMERGENCY_HUNGER := 20.0
const EMERGENCY_THIRST := 25.0
const AUTO_FEEDER_PRICE := 500
const AUTO_FEEDER_REQUIRED_AFFECTION := 100
const AUTO_FEEDER_TRIGGER_BELOW := 50.0
const AUTO_FEEDER_CARE_COST := 1
const AUTO_FEEDER_COIN_RESERVE := 5
const AUTO_FEEDER_CARE_ORDER := ["thirst", "hunger", "energy"]
const WISH_FOR_NEED := {"hunger": "feed", "thirst": "water", "energy": "sleep"}
const WISH_ACTIONS := ["feed", "water", "pet", "sleep", "work"]
const WISH_COMPLETE_MOOD := 25.0
const WISH_COMPLETE_XP := 2
const FEED_WISH_BELOW := STAT_MAX - FEED_AMOUNT
const WATER_WISH_BELOW := STAT_MAX - WATER_AMOUNT
const SLEEP_WISH_BELOW := 70.0
const WORK_WISH_MIN_ENERGY := 40.0
const WORK_WISH_MIN_HUNGER := 20.0
const WORK_WISH_MIN_THIRST := 30.0
const DRINK_OR_EAT_WISH_CANCEL_ABOVE := 92.0
const FEED_WISH_BASE_WEIGHT := 15
const WATER_WISH_BASE_WEIGHT := 15
const SLEEP_WISH_BASE_WEIGHT := 12
const PET_WISH_BASE_WEIGHT := 12
const WORK_WISH_WEIGHT := 12

const DEFAULT_DATA := {
	"save_version": SAVE_VERSION,
	"hunger": 80.0,
	"thirst": 80.0,
	"energy": 80.0,
	"mood": 72.0,
	"coins": 20,
	"level": 1,
	"xp": 0,
	"care": 0,
	"affection": 0,
	"last_companion_date": "",
	"companion_streak": 0,
	"total_companion_days": 0,
	"longest_companion_streak": 0,
	"last_seen": 0,
	"last_decay_at": 0,
	"wish_action": "",
	"wish_expires_at": 0,
	"next_wish_at": 0,
	"wish_intro_seen": false,
	"last_wish_affection_date": "",
	"wish_notice_version": 0,
	"last_pet_reward_at": 0,
	"visual_scale": PetVisualScaleScript.DEFAULT_VALUE,
	"auto_feeder_owned": false,
	"auto_feeder_enabled": false,
}

var data: Dictionary = DEFAULT_DATA.duplicate(true)
var save_path := DEFAULT_SAVE_PATH
var clock = PetClockScript.new()
var repository = PetStateRepositoryScript.new()
var _clock_accumulator := 0.0
var _companion_check_accumulator := 0.0
var _action_busy := false
var _next_request_id := 1
var _action_results: Dictionary = {}
var _initialized := false
var _sleeping := false
var _sleep_accumulator := 0.0
var _sleep_energy_before := 0.0
var _sleep_recovered := 0.0
var _sleep_is_auto := false
var focus_mode := false
var _need_was_low_at_last_check := {"hunger": false, "thirst": false, "energy": false}
var _auto_feeder_paused_notified := false


func _ready() -> void:
	call_deferred("_initialize_if_needed")


func configure_profile(character_id: String) -> void:
	var safe_id := character_id.strip_edges().to_lower().validate_filename()
	safe_id = safe_id.replace(" ", "_")
	if safe_id.is_empty():
		safe_id = "default"
	var profile_save_path := "user://profiles/%s/save_v2.json" % safe_id
	if _initialized and save_path == profile_save_path:
		return
	save_path = profile_save_path
	data = DEFAULT_DATA.duplicate(true)
	_clock_accumulator = 0.0
	_companion_check_accumulator = 0.0
	_action_busy = false
	_sleeping = false
	_sleep_accumulator = 0.0
	_sleep_recovered = 0.0
	_action_results.clear()
	_initialized = false
	_initialize_if_needed()


func _initialize_if_needed() -> void:
	if _initialized:
		return

	_initialized = true
	load_state()

	_freeze_time_while_closed()
	_update_companion_record()

	_ensure_wish_schedule()
	save_state()
	emit_changed()


func _freeze_time_while_closed() -> void:
	data.last_decay_at = _now()


func _process(delta: float) -> void:
	if _sleeping:
		_process_sleep(delta)
	_clock_accumulator += delta
	_companion_check_accumulator += delta

	if _clock_accumulator < 1.0:
		return

	_clock_accumulator = fmod(_clock_accumulator, 1.0)

	var changed_by_companion := false

	if _companion_check_accumulator >= COMPANION_CHECK_INTERVAL_SECONDS:
		_companion_check_accumulator = fmod(
			_companion_check_accumulator,
			COMPANION_CHECK_INTERVAL_SECONDS
		)
		changed_by_companion = _update_companion_record()

	var changed_by_decay := _apply_elapsed_decay(_now(), MAX_DECAY_CATCH_UP_INTERVALS)

	_update_wish()

	if changed_by_decay or changed_by_companion:
		_commit()

	if changed_by_decay:
		_run_auto_feeder()


func pet() -> void:
	var request_id := _begin_action("pet")
	if request_id <= 0:
		return
	var played: bool = await _wait_for_action_result(request_id)
	if not played:
		_abort_action("pet_failed", "摸摸動畫無法播放，請檢查角色包。")
		return
	var now := _now()
	var rewarded := now >= int(data.last_pet_reward_at) + PET_REWARD_COOLDOWN_SECONDS
	if rewarded:
		data.last_pet_reward_at = now
		data.mood = _limit(data.mood + PET_REWARD_MOOD)
		data.care += 1
		_add_xp(CARE_XP)
	else:
		data.mood = _limit(data.mood + PET_COOLDOWN_MOOD)
	var message := "嘿嘿！再摸一下！" if rewarded else "很舒服，不過先讓我休息一下～"
	message += _complete_wish("pet")
	_finish_action("pet_rewarded" if rewarded else "pet_cooldown", message)


func feed() -> void:
	if _action_busy:
		_request_message("action_busy", "先等目前的動作完成～")
		return

	if data.hunger >= STAT_MAX:
		_request_message("feed_full", "肚子已經很飽了，晚點再吃吧。")
		return

	var emergency := is_emergency_ration_available("feed")
	if not emergency and data.coins < FEED_COST:
		_request_message("feed_no_coins", "需要 %d 枚金幣，先去工作吧。" % FEED_COST)
		return

	var request_id := _begin_action("eat")

	if request_id <= 0:
		return

	var played: bool = await _wait_for_action_result(request_id)

	if not played:
		_abort_action("feed_failed", "餵食動畫無法播放，沒有扣除金幣。")
		return

	_need_was_low_at_last_check.hunger = false
	if emergency:
		data.hunger = maxf(float(data.hunger), EMERGENCY_HUNGER)
		_finish_action("feed_emergency", "肚子好餓……先吃點簡單的，吃完就能去工作了。")
		return

	data.coins -= FEED_COST
	data.hunger = _limit(float(data.hunger) + FEED_AMOUNT)
	data.mood = _limit(float(data.mood) + CARE_MOOD)
	data.care += 1

	_add_xp(CARE_XP)

	_finish_action(
		"feed_complete",
		"好吃！一下就吃光了！"
		+ _complete_wish("feed")
	)


func water() -> void:
	if _action_busy:
		_request_message("action_busy", "先等目前的動作完成～")
		return

	if data.thirst >= STAT_MAX:
		_request_message("water_full", "現在不渴，晚點再喝吧。")
		return

	var emergency := is_emergency_ration_available("water")
	if not emergency and data.coins < WATER_COST:
		_request_message("water_no_coins", "需要 %d 枚金幣，先去工作吧。" % WATER_COST)
		return

	var request_id := _begin_action("drink")

	if request_id <= 0:
		return

	var played: bool = await _wait_for_action_result(request_id)

	if not played:
		_abort_action("water_failed", "喝水動畫無法播放，沒有扣除金幣。")
		return

	_need_was_low_at_last_check.thirst = false
	if emergency:
		data.thirst = maxf(float(data.thirst), EMERGENCY_THIRST)
		_finish_action("water_emergency", "好渴……先喝點水，喝完就能去工作了。")
		return

	data.coins -= WATER_COST
	data.thirst = _limit(float(data.thirst) + WATER_AMOUNT)
	data.mood = _limit(float(data.mood) + CARE_MOOD)
	data.care += 1

	_add_xp(CARE_XP)

	_finish_action(
		"water_complete",
		"咕嚕咕嚕，好清爽！"
		+ _complete_wish("water")
	)


func sleep() -> void:
	var request_id := _begin_action("sleep")
	if request_id <= 0:
		return
	var played: bool = await _wait_for_action_result(request_id)
	if not played:
		_abort_action("sleep_failed", "睡覺動畫無法播放。")
		return
	_need_was_low_at_last_check.energy = false
	if float(data.energy) >= STAT_MAX:
		_finish_action(
			"sleep_full",
			"雖然很有精神，還是舒服地瞇了一會。" + _complete_wish("sleep")
		)
		return
	_start_sleep_recovery(false)


func _start_sleep_recovery(automatic: bool) -> void:
	_sleeping = true
	_sleep_is_auto = automatic
	_sleep_accumulator = 0.0
	_sleep_energy_before = float(data.energy)
	_sleep_recovered = 0.0
	sleep_started.emit()
	emit_changed()


func work() -> void:
	if _action_busy:
		_request_message("action_busy", "先等目前的動作完成～")
		return

	if data.energy < WORK_MIN_ENERGY:
		_request_message("work_tired", "太累了，先睡一下吧。")
		return

	if data.hunger < WORK_MIN_HUNGER:
		_request_message("work_hungry", "肚子太餓了，吃飽再工作吧。")
		return

	if data.thirst < WORK_MIN_THIRST:
		_request_message("work_thirsty", "太渴了，喝水後再工作吧。")
		return

	var request_id := _begin_action("work")

	if request_id <= 0:
		return

	var played: bool = await _wait_for_action_result(request_id)

	if not played:
		_abort_action("work_failed", "工作動畫無法播放，沒有結算獎勵。")
		return

	var earned_coins := _apply_work_result()

	_finish_action(
		"work_complete",
		"工作完成！\n賺取 %d 枚金幣。" % earned_coins
		+ _complete_wish("work")
	)


func _process_sleep(delta: float) -> void:
	_sleep_accumulator += delta
	if _sleep_accumulator < SLEEP_RECOVERY_INTERVAL_SECONDS:
		return
	_sleep_accumulator = fmod(
		_sleep_accumulator, SLEEP_RECOVERY_INTERVAL_SECONDS
	)
	var before := float(data.energy)
	data.energy = _limit(before + SLEEP_ENERGY_PER_TICK)
	_sleep_recovered += float(data.energy) - before
	emit_changed()
	if float(data.energy) >= STAT_MAX:
		_end_sleep("natural")


func wake_sleep(reason := "user") -> bool:
	if not _sleeping:
		return false
	_end_sleep(reason)
	return true


func _end_sleep(reason: String) -> void:
	if not _sleeping:
		return
	var natural := reason == "natural"
	_sleeping = false
	_sleep_accumulator = 0.0
	_action_busy = false
	sleep_ended.emit(reason)
	var automatic := _sleep_is_auto
	_sleep_is_auto = false
	if natural and automatic:
		_request_message("sleep_recovered", "睡飽了，精神完全恢復！")
	elif natural:
		data.mood = _limit(float(data.mood) + CARE_MOOD)
		if _sleep_energy_before < SLEEP_XP_REQUIRES_ENERGY_BELOW:
			_add_xp(CARE_XP)
		_request_message(
			"sleep_recovered",
			"睡飽了，精神完全恢復！" + _complete_wish("sleep")
		)
	else:
		_request_message(
			"sleep_woken",
			"醒來了，這次恢復了 %.0f 點體力。" % _sleep_recovered
		)
	_sleep_recovered = 0.0
	_commit()


func _apply_work_result() -> int:
	var coin_reward := _work_coin_reward()

	data.energy = _limit(float(data.energy) - WORK_ENERGY_COST)
	data.hunger = _limit(float(data.hunger) - WORK_HUNGER_COST)
	data.thirst = _limit(float(data.thirst) - WORK_THIRST_COST)
	data.coins += coin_reward

	_add_xp(WORK_XP)

	return coin_reward


func is_action_busy() -> bool:
	return _action_busy


func is_sleeping() -> bool:
	return _sleeping


func is_emergency_ration_available(action: String) -> bool:
	match action:
		"feed":
			return int(data.coins) < FEED_COST and float(data.hunger) < WORK_MIN_HUNGER
		"water":
			return int(data.coins) < WATER_COST and float(data.thirst) < WORK_MIN_THIRST
	return false


func care_cost_text(action: String) -> String:
	match action:
		"feed":
			if is_emergency_ration_available("feed"):
				return "緊急配給，免費"
			return "%d 金幣" % FEED_COST
		"water":
			if is_emergency_ration_available("water"):
				return "緊急配給，免費"
			return "%d 金幣" % WATER_COST
		"work":
			return "賺取金幣"
	return ""


static func auto_feeder_tooltip() -> String:
	return (
		"自動餵食器
"
		+ "數值低於 %d 且一段時間未照顧時，自動花 %d 枚金幣補滿飽食或水分，體力不足則進入睡眠。
"
		% [int(AUTO_FEEDER_TRIGGER_BELOW), AUTO_FEEDER_CARE_COST]
		+ "金幣剩 %d 枚時暫停，不增加心情和 XP。" % AUTO_FEEDER_COIN_RESERVE
	)


func is_auto_feeder_unlocked() -> bool:
	return int(data.affection) >= AUTO_FEEDER_REQUIRED_AFFECTION


func can_buy_auto_feeder() -> bool:
	return not bool(data.auto_feeder_owned) \
		and is_auto_feeder_unlocked() \
		and int(data.coins) >= AUTO_FEEDER_PRICE


func buy_auto_feeder() -> bool:
	if not can_buy_auto_feeder():
		return false
	data.coins -= AUTO_FEEDER_PRICE
	data.auto_feeder_owned = true
	data.auto_feeder_enabled = true
	_request_message("auto_feeder_bought", "買到自動餵食器了！之後的飽食、水分和體力交給它照顧。")
	_commit()
	return true


func set_auto_feeder_enabled(value: bool) -> void:
	if not bool(data.auto_feeder_owned) or bool(data.auto_feeder_enabled) == value:
		return
	data.auto_feeder_enabled = value
	for need: String in _need_was_low_at_last_check:
		_need_was_low_at_last_check[need] = false
	_commit()


func is_auto_feeder_active() -> bool:
	return bool(data.auto_feeder_owned) and bool(data.auto_feeder_enabled)


func is_auto_feeder_paused() -> bool:
	return is_auto_feeder_active() \
		and int(data.coins) - AUTO_FEEDER_CARE_COST < AUTO_FEEDER_COIN_RESERVE


func _run_auto_feeder() -> void:
	if not is_auto_feeder_active() or _sleeping or _action_busy:
		return
	if not is_auto_feeder_paused():
		_auto_feeder_paused_notified = false
	for need: String in _needs_low_for_two_checks():
		if not _still_needs_auto_care(need):
			continue
		if _sleeping or _action_busy:
			return
		if _is_left_for_player_wish(need):
			continue
		if need == "energy":
			if focus_mode:
				continue
			await _auto_sleep()
			return
		if is_auto_feeder_paused():
			_notify_auto_feeder_paused_once()
			continue
		if focus_mode:
			_apply_auto_refill(need)
			continue
		if not await _try_auto_refill(need):
			return


func _needs_low_for_two_checks() -> Array[String]:
	var due: Array[String] = []
	for need: String in AUTO_FEEDER_CARE_ORDER:
		if float(data[need]) >= AUTO_FEEDER_TRIGGER_BELOW:
			_need_was_low_at_last_check[need] = false
		elif bool(_need_was_low_at_last_check[need]):
			due.append(need)
		else:
			_need_was_low_at_last_check[need] = true
	return due


func _still_needs_auto_care(need: String) -> bool:
	return bool(_need_was_low_at_last_check[need]) 		and float(data[need]) < AUTO_FEEDER_TRIGGER_BELOW


func _is_left_for_player_wish(need: String) -> bool:
	return has_active_wish() and String(data.wish_action) == WISH_FOR_NEED[need]


func _notify_auto_feeder_paused_once() -> void:
	if _auto_feeder_paused_notified:
		return
	_auto_feeder_paused_notified = true
	_request_message("auto_feeder_paused", "金幣不夠了，自動餵食器先休息囉。")
	emit_changed()


func _try_auto_refill(need: String) -> bool:
	var request_id := _begin_action("eat" if need == "hunger" else "drink")
	if request_id <= 0:
		return false
	var played: bool = await _wait_for_action_result(request_id)
	if not played:
		_action_busy = false
		emit_changed()
		return false
	_apply_auto_refill(need)
	return true


func _apply_auto_refill(need: String) -> void:
	data.coins -= AUTO_FEEDER_CARE_COST
	data[need] = STAT_MAX
	_need_was_low_at_last_check[need] = false
	if need == "hunger":
		_finish_action("auto_feeder_feed", "自動餵食器送來了食物，吃飽了！")
	else:
		_finish_action("auto_feeder_water", "自動餵食器補滿了水，好清爽！")


func _auto_sleep() -> void:
	var request_id := _begin_action("sleep")
	if request_id <= 0:
		return
	var played: bool = await _wait_for_action_result(request_id)
	if not played:
		_action_busy = false
		emit_changed()
		return
	_need_was_low_at_last_check.energy = false
	_request_message("auto_feeder_sleep", "體力不足，自動餵食器讓它進入睡眠。")
	_start_sleep_recovery(true)


func wish_text() -> String:
	if not has_active_wish():
		return "目前沒有願望"
	var remaining := maxi(int(data.wish_expires_at) - _now(), 0)
	var minutes := maxi(ceili(remaining / 60.0), 1)
	match String(data.wish_action):
		"feed":
			return "想吃東西（剩餘約 %d 分鐘）" % minutes
		"water":
			return "想喝水（剩餘約 %d 分鐘）" % minutes
		"pet":
			return "想被摸摸（剩餘約 %d 分鐘）" % minutes
		"sleep":
			return "想睡一下（剩餘約 %d 分鐘）" % minutes
		"work":
			return "想工作（完成一次工作，剩餘約 %d 分鐘）" % minutes
		_:
			return "目前沒有願望"


func has_active_wish(now := -1) -> bool:
	var current_time: int = _now() if now < 0 else now
	return not String(data.wish_action).is_empty() \
		and int(data.wish_expires_at) > current_time


func _begin_action(action: String) -> int:
	if _action_busy:
		_request_message("action_busy", "先等目前的動作完成～")
		return 0
	_action_busy = true
	var request_id := _next_request_id
	_next_request_id += 1
	action_requested.emit(action, request_id)
	return request_id


func receive_action_completed(request_id: int, _action: String, success: bool) -> void:
	if request_id <= 0:
		return
	_action_results[request_id] = success
	action_result_available.emit(request_id)


func _wait_for_action_result(request_id: int) -> bool:
	while not _action_results.has(request_id):
		await action_result_available
	var success := bool(_action_results[request_id])
	_action_results.erase(request_id)
	return success


func _finish_action(key: String, message: String) -> void:
	_action_busy = false
	_request_message(key, message)
	_commit()


func _abort_action(key: String, message: String) -> void:
	_action_busy = false
	_request_message(key, message)
	emit_changed()


func _request_message(key: String, fallback: String) -> void:
	message_requested.emit(key, fallback)


func _complete_wish(action: String) -> String:
	if String(data.wish_action) != action or not has_active_wish():
		return ""
	_end_wish(_now())
	data.mood = _limit(data.mood + WISH_COMPLETE_MOOD)
	_add_xp(WISH_COMPLETE_XP)
	if _grant_daily_wish_affection():
		return "\n願望完成！心情大幅提升，親密度和 XP 也增加了。"
	return "\n願望完成！心情大幅提升，XP 也增加了。"


func _grant_daily_wish_affection() -> bool:
	var today := clock.local_date()
	var last_date := String(data.last_wish_affection_date)
	if not _is_valid_date(today):
		return false
	if _is_valid_date(last_date) and _days_between(last_date, today) <= 0:
		return false
	data.last_wish_affection_date = today
	_add_affection(1)
	return true


func _update_wish() -> void:
	var now := _now()
	if not String(data.wish_action).is_empty():
		if not _wish_is_sensible(String(data.wish_action)) or not has_active_wish(now):
			_end_wish(now)
			_commit()
		return
	if now < int(data.next_wish_at):
		return
	var action := _choose_wish()
	data.wish_action = action
	data.wish_expires_at = now + WISH_DURATION_SECONDS
	data.wish_intro_seen = true
	wish_started.emit(action)
	_commit()


func _end_wish(now: int) -> void:
	data.wish_action = ""
	data.wish_expires_at = 0
	data.next_wish_at = now + randi_range(WISH_MIN_SECONDS, WISH_MAX_SECONDS)


func _choose_wish() -> String:
	var weighted := _wish_candidates()
	var total := 0
	for candidate: Dictionary in weighted:
		total += int(candidate.weight)
	var roll := randi_range(1, total)
	var ceiling := 0
	for candidate: Dictionary in weighted:
		ceiling += int(candidate.weight)
		if roll <= ceiling:
			return String(candidate.action)
	return "pet"


func _wish_candidates() -> Array[Dictionary]:
	var weighted: Array[Dictionary] = []
	if data.hunger <= FEED_WISH_BELOW:
		weighted.append({
			"action": "feed",
			"weight": FEED_WISH_BASE_WEIGHT + int(FEED_WISH_BELOW - data.hunger),
		})
	if data.thirst <= WATER_WISH_BELOW:
		weighted.append({
			"action": "water",
			"weight": WATER_WISH_BASE_WEIGHT + int(WATER_WISH_BELOW - data.thirst),
		})
	if data.energy <= SLEEP_WISH_BELOW:
		weighted.append({
			"action": "sleep",
			"weight": SLEEP_WISH_BASE_WEIGHT + int(SLEEP_WISH_BELOW - data.energy),
		})
	weighted.append({
		"action": "pet",
		"weight": PET_WISH_BASE_WEIGHT + int(STAT_MAX - data.mood),
	})
	if data.energy >= WORK_WISH_MIN_ENERGY 			and data.hunger >= WORK_WISH_MIN_HUNGER 			and data.thirst >= WORK_WISH_MIN_THIRST:
		weighted.append({"action": "work", "weight": WORK_WISH_WEIGHT})
	return weighted


func _wish_is_sensible(action: String) -> bool:
	match action:
		"feed":
			return data.hunger <= DRINK_OR_EAT_WISH_CANCEL_ABOVE
		"water":
			return data.thirst <= DRINK_OR_EAT_WISH_CANCEL_ABOVE
		"sleep":
			return true
		"work":
			return data.energy >= WORK_MIN_ENERGY \
				and data.hunger >= WORK_MIN_HUNGER \
				and data.thirst >= WORK_MIN_THIRST
		_:
			return true


func _ensure_wish_schedule() -> void:
	var now := _now()
	data.wish_notice_version = 1
	if int(data.next_wish_at) <= 0 and String(data.wish_action).is_empty():
		if bool(data.wish_intro_seen):
			data.next_wish_at = now + randi_range(WISH_MIN_SECONDS, WISH_MAX_SECONDS)
		else:
			data.next_wish_at = now + randi_range(
				FIRST_WISH_MIN_SECONDS, FIRST_WISH_MAX_SECONDS
			)
	data.save_version = SAVE_VERSION


func save_state() -> void:
	data.last_seen = _now()
	repository.save(data, save_path)


func load_state() -> void:
	var parsed: Variant = repository.load(save_path)
	if not parsed is Dictionary:
		return
	for key: String in data.keys():
		if parsed.has(key):
			data[key] = parsed[key]
	_normalize_loaded_data()


func emit_changed() -> void:
	changed.emit(get_snapshot())


func get_snapshot() -> Dictionary:
	var snapshot := data.duplicate(true)

	snapshot.wish_text = wish_text()
	snapshot.has_active_wish = has_active_wish()
	snapshot.lowest_need = _lowest_need()
	snapshot.xp_to_next_level = _xp_to_next_level()
	snapshot.auto_feeder_unlocked = is_auto_feeder_unlocked()
	snapshot.auto_feeder_paused = is_auto_feeder_paused()

	return snapshot


func _commit() -> void:
	save_state()
	emit_changed()

func _update_companion_record(date_override := "") -> bool:
	var today: String = (
		date_override
		if not date_override.is_empty()
		else clock.local_date()
	)
	if not _is_valid_date(today):
		return false

	var last_date := String(data.get("last_companion_date", ""))
	if not _is_valid_date(last_date):
		data.companion_streak = 1
	else:
		var days_since_last := _days_between(last_date, today)
		if days_since_last <= 0:
			return false
		if days_since_last == 1:
			data.companion_streak = maxi(int(data.companion_streak), 0) + 1
		else:
			data.companion_streak = 1

	data.total_companion_days = maxi(int(data.total_companion_days), 0) + 1
	data.longest_companion_streak = maxi(
		int(data.longest_companion_streak),
		int(data.companion_streak)
	)
	data.last_companion_date = today
	_add_affection(1)
	return true


func _is_valid_date(date_string: String) -> bool:
	return _date_to_day_number(date_string) >= 0


func _days_between(earlier_date: String, later_date: String) -> int:
	return _date_to_day_number(later_date) - _date_to_day_number(earlier_date)


func _date_to_day_number(date_string: String) -> int:
	if date_string.split("-").size() != 3:
		return -1
	return int(Time.get_unix_time_from_datetime_string(date_string) / SECONDS_PER_DAY)


func _lowest_need() -> float:
	return minf(
		float(data.hunger),
		minf(
			float(data.thirst),
			float(data.energy)
		)
	)


func _work_coin_reward() -> int:
	var efficiency := (
		float(data.energy) * WORK_EFFICIENCY_ENERGY_WEIGHT
		+ float(data.mood) * WORK_EFFICIENCY_MOOD_WEIGHT
	) / STAT_MAX
	return clampi(
		roundi(lerpf(WORK_MIN_COINS, WORK_MAX_COINS, efficiency)),
		WORK_MIN_COINS,
		WORK_MAX_COINS
	)


func _add_affection(amount: int) -> void:
	data.affection = clampi(int(data.affection) + amount, 0, AFFECTION_MAX)


func _add_xp(amount: int) -> void:
	data.xp += amount
	while data.xp >= _xp_to_next_level():
		data.xp -= _xp_to_next_level()
		data.level += 1
		data.mood = _limit(data.mood + LEVEL_UP_MOOD)
		_add_affection(1)
		_request_message("level_up", "升級了！現在是第 %d 級。" % data.level)


func _xp_to_next_level() -> int:
	return int(data.level) * XP_PER_LEVEL_STEP


func set_visual_scale(value: float) -> void:
	var normalized: float = PetVisualScaleScript.normalize(value)
	if is_equal_approx(float(data.visual_scale), normalized):
		return
	data.visual_scale = normalized
	_commit()


func _apply_elapsed_decay(now: int, maximum_intervals: int) -> bool:
	var last_decay := int(data.get("last_decay_at", 0))

	if last_decay <= 0 or last_decay > now:
		data.last_decay_at = now
		return false

	var available_intervals := int(
		(now - last_decay) / float(DECAY_INTERVAL_SECONDS)
	)

	var intervals: int = mini(
		available_intervals,
		maximum_intervals
	)

	if intervals <= 0:
		return false

	for _interval in intervals:
		data.hunger = _limit(float(data.hunger) - HUNGER_DECAY_PER_INTERVAL)
		data.thirst = _limit(float(data.thirst) - THIRST_DECAY_PER_INTERVAL)
		data.energy = _limit(float(data.energy) - ENERGY_DECAY_PER_INTERVAL)
		data.mood = _limit(float(data.mood) - _mood_decay_for_lowest_need())

	data.last_decay_at = (
		now
		if available_intervals > maximum_intervals
		else last_decay + intervals * DECAY_INTERVAL_SECONDS
	)

	return true


func _mood_decay_for_lowest_need() -> float:
	var lowest := _lowest_need()
	if lowest < CRITICAL_NEED_BELOW:
		return MOOD_DECAY_WHEN_CRITICAL
	if lowest < POOR_NEED_BELOW:
		return MOOD_DECAY_WHEN_POOR
	return 0.0


func _normalize_loaded_data() -> void:
	for key: String in [
		"hunger",
		"thirst",
		"energy",
		"mood",
		"affection"
	]:
		data[key] = _limit(float(data.get(key, 0.0)))

	data.last_companion_date = String(
		data.get("last_companion_date", "")
	)

	data.companion_streak = maxi(
		int(data.get("companion_streak", 0)),
		0
	)

	data.total_companion_days = maxi(
		int(data.get("total_companion_days", 0)),
		data.companion_streak
	)

	data.longest_companion_streak = maxi(
		int(data.get("longest_companion_streak", 0)),
		data.companion_streak
	)

	if (
		not data.last_companion_date.is_empty()
		and not _is_valid_date(data.last_companion_date)
	):
		data.last_companion_date = ""
		data.companion_streak = 0

	data.last_wish_affection_date = String(data.get("last_wish_affection_date", ""))
	if not _is_valid_date(data.last_wish_affection_date):
		data.last_wish_affection_date = ""

	data.coins = maxi(int(data.coins), 0)
	data.level = maxi(int(data.level), 1)
	data.xp = maxi(int(data.xp), 0)
	data.care = maxi(int(data.care), 0)

	data.visual_scale = PetVisualScaleScript.normalize(float(data.visual_scale))

	data.auto_feeder_owned = bool(data.get("auto_feeder_owned", false))
	data.auto_feeder_enabled = (
		data.auto_feeder_owned and bool(data.get("auto_feeder_enabled", false))
	)

	for key: String in [
		"last_seen",
		"last_decay_at",
		"wish_expires_at",
		"next_wish_at",
		"last_pet_reward_at"
	]:
		data[key] = maxi(
			int(data.get(key, 0)),
			0
		)

	if not String(data.wish_action).is_empty() and String(data.wish_action) not in WISH_ACTIONS:
		data.wish_action = ""
		data.wish_expires_at = 0


func _now() -> int:
	return clock.now()


func _limit(value: float) -> float:
	return clampf(value, 0.0, STAT_MAX)
