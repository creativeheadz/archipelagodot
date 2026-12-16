class_name TomlParser
extends RefCounted
## Lightweight TOML parser for Archipelago's data/packs/* content definitions.
## Supports comments, [tables], [[array_of_tables]], nested dotted headers,
## inline tables { a = 1, b = "x" }, arrays (including multi-line), numbers, bools, strings.


static func parse_file(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("TomlParser: Could not open %s" % path)
		return {}
	var text := file.get_as_text()
	file.close()
	return parse(text)


static func parse(text: String) -> Dictionary:
	var root: Dictionary = {}
	var current: Dictionary = root
	var raw_lines := text.split("\n")
	var idx := 0
	while idx < raw_lines.size():
		var line := _strip_comment(raw_lines[idx]).strip_edges()
		idx += 1
		if line.is_empty():
			continue

		# Array of tables [[a.b]]
		if line.begins_with("[[") and line.ends_with("]]"):
			var header := line.substr(2, line.length() - 4).strip_edges()
			var parts := header.split(".")
			current = _enter_array_table(root, parts)
			continue

		# Standard table [a.b]
		if line.begins_with("[") and line.ends_with("]"):
			var header := line.substr(1, line.length() - 2).strip_edges()
			var parts := header.split(".")
			current = _enter_table(root, parts)
			continue

		# Key = Value (handle multi-line arrays/inline tables)
		var eq := line.find("=")
		if eq <= 0:
			continue
		var key := line.substr(0, eq).strip_edges().trim_prefix("\"").trim_suffix("\"")
		var val_str := line.substr(eq + 1).strip_edges()
		while _unclosed_delimiters(val_str) > 0 and idx < raw_lines.size():
			var next_line := _strip_comment(raw_lines[idx]).strip_edges()
			idx += 1
			val_str += " " + next_line
		current[key] = _parse_value(val_str)
	return root


static func _enter_table(root: Dictionary, parts: PackedStringArray) -> Dictionary:
	var target: Dictionary = root
	for p in parts:
		var k := p.strip_edges()
		if not target.has(k):
			target[k] = {}
		var entry = target[k]
		if entry is Array and entry.size() > 0:
			target = entry[entry.size() - 1]
		elif entry is Dictionary:
			target = entry
		else:
			target[k] = {}
			target = target[k]
	return target


static func _enter_array_table(root: Dictionary, parts: PackedStringArray) -> Dictionary:
	var target: Dictionary = root
	for i in range(parts.size() - 1):
		var k := parts[i].strip_edges()
		if not target.has(k):
			target[k] = {}
		var entry = target[k]
		if entry is Array and entry.size() > 0:
			target = entry[entry.size() - 1]
		elif entry is Dictionary:
			target = entry
	var last := parts[parts.size() - 1].strip_edges()
	if not target.has(last) or not (target[last] is Array):
		target[last] = []
	var new_obj: Dictionary = {}
	target[last].append(new_obj)
	return new_obj


static func _strip_comment(line: String) -> String:
	var in_str := false
	var escaped := false
	for i in range(line.length()):
		var ch := line[i]
		if escaped:
			escaped = false
			continue
		if ch == "\\" and in_str:
			escaped = true
			continue
		if ch == "\"":
			in_str = not in_str
		elif ch == "#" and not in_str:
			return line.substr(0, i)
	return line


static func _unclosed_delimiters(s: String) -> int:
	var in_str := false
	var escaped := false
	var depth := 0
	for i in range(s.length()):
		var ch := s[i]
		if escaped:
			escaped = false
			continue
		if ch == "\\" and in_str:
			escaped = true
			continue
		if ch == "\"":
			in_str = not in_str
		elif not in_str:
			if ch == "[" or ch == "{":
				depth += 1
			elif ch == "]" or ch == "}":
				depth -= 1
	return depth


static func _parse_value(raw: String) -> Variant:
	var s := raw.strip_edges()
	if s.is_empty():
		return ""
	if s.begins_with("\"") and s.ends_with("\"") and s.length() >= 2:
		return s.substr(1, s.length() - 2).replace("\\\"", "\"").replace("\\n", "\n")
	if s.begins_with("'") and s.ends_with("'") and s.length() >= 2:
		return s.substr(1, s.length() - 2)
	if s == "true":
		return true
	if s == "false":
		return false
	if s.begins_with("[") and s.ends_with("]"):
		return _parse_array(s.substr(1, s.length() - 2))
	if s.begins_with("{") and s.ends_with("}"):
		return _parse_inline_table(s.substr(1, s.length() - 2))
	if s.is_valid_int():
		return int(s)
	if s.is_valid_float():
		return float(s)
	return s


static func _parse_array(inner: String) -> Array:
	var items: Array = []
	for part in _split_top_level(inner, ","):
		var t := part.strip_edges()
		if not t.is_empty():
			items.append(_parse_value(t))
	return items


static func _parse_inline_table(inner: String) -> Dictionary:
	var dict: Dictionary = {}
	for part in _split_top_level(inner, ","):
		var t := part.strip_edges()
		if t.is_empty():
			continue
		var eq := t.find("=")
		if eq <= 0:
			continue
		var k := t.substr(0, eq).strip_edges().trim_prefix("\"").trim_suffix("\"")
		var v := t.substr(eq + 1).strip_edges()
		dict[k] = _parse_value(v)
	return dict


static func _split_top_level(s: String, sep: String) -> Array[String]:
	var out: Array[String] = []
	var in_str := false
	var escaped := false
	var depth := 0
	var start := 0
	for i in range(s.length()):
		var ch := s[i]
		if escaped:
			escaped = false
			continue
		if ch == "\\" and in_str:
			escaped = true
			continue
		if ch == "\"":
			in_str = not in_str
		elif not in_str:
			if ch == "[" or ch == "{":
				depth += 1
			elif ch == "]" or ch == "}":
				depth -= 1
			elif ch == sep and depth == 0:
				out.append(s.substr(start, i - start))
				start = i + 1
	out.append(s.substr(start))
	return out
