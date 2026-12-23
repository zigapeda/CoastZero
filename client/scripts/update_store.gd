extends RefCounted

const VERSION := "application/config/version"


static func valid(version: String) -> bool:
	var parts := version.split(".")
	if parts.size() != 3:
		return false
	for part in parts:
		if part.length() > 9 or not part.is_valid_int() or str(int(part)) != part or int(part) < 0:
			return false
	return true


static func newer(candidate: String, installed: String) -> bool:
	if not valid(candidate) or not valid(installed):
		return false
	var a := candidate.split(".")
	var b := installed.split(".")
	for i in 3:
		if a[i] != b[i]:
			return int(a[i]) > int(b[i])
	return false
