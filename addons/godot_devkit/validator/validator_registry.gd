extends RefCounted
## Name-keyed validator registry. The framework registers NOTHING — projects
## register configured instances through their devkit registration scripts
## (RaptorValidator parity: the framework is a socket, never a policy).

var _validators: Dictionary = {}


func register(validator: RefCounted) -> void:
	var name := String(validator.validator_name())
	if _validators.has(name):
		push_warning("[devkit] validator '%s' replaced" % name)
	_validators[name] = validator


func unregister(name: String) -> void:
	_validators.erase(name)


func names() -> Array:
	var out := _validators.keys()
	out.sort()
	return out


func find(name: String) -> RefCounted:
	return _validators.get(name)


func size() -> int:
	return _validators.size()
