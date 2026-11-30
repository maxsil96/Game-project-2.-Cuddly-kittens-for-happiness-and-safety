extends Button
## A release may activate only the command displayed at button-down.
signal command_pressed

var _binding: Array = []
var _next_press := 0
var _active_press := 0

func _init() -> void:
	button_down.connect(_capture_press)
	button_up.connect(_queue_release_cleanup)
	pressed.connect(_activate_command)

func set_command_binding(binding: Array) -> void:
	if binding != _binding:
		_binding = binding.duplicate(true)
		cancel_command_press()

func cancel_command_press() -> void:
	_active_press = 0

func _capture_press() -> void:
	if _binding.is_empty() or disabled:
		return
	_next_press += 1
	_active_press = _next_press

func _queue_release_cleanup() -> void:
	# BaseButton can emit button_up before pressed. Defer cleanup for a
	# release outside the button, and identify the specific press to clear.
	_clear_released_press.call_deferred(_active_press)

func _clear_released_press(press: int) -> void:
	if _active_press == press:
		cancel_command_press()

func _activate_command() -> void:
	if _active_press == 0 or disabled or not is_visible_in_tree():
		return
	cancel_command_press()
	command_pressed.emit()
