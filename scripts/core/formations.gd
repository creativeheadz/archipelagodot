class_name Formations
extends RefCounted
## Unit formation geometry (Box / Line / Wedge / Loose) matching Archipelago sim_core.

enum Kind {
	BOX,
	LINE,
	WEDGE,
	LOOSE,
}

const LABELS := {
	Kind.BOX: "Box",
	Kind.LINE: "Line",
	Kind.WEDGE: "Wedge",
	Kind.LOOSE: "Loose",
}


static func label(kind: int) -> String:
	return str(LABELS.get(kind, "Box"))


static func compute_offsets(kind: int, count: int, spacing: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if count <= 0:
		return out
	if count == 1:
		out.append(Vector2.ZERO)
		return out

	match kind:
		Kind.BOX:
			var cols := maxi(1, int(ceil(sqrt(float(count)))))
			var rows := int(ceil(float(count) / float(cols)))
			var y_center := float(rows - 1) * 0.5
			for i in range(count):
				var row := i / cols
				var col := i % cols
				var row_len := (count - row * cols) if (row + 1 == rows) else cols
				var x_center := float(row_len - 1) * 0.5
				out.append(Vector2((float(col) - x_center) * spacing, (float(row) - y_center) * spacing))

		Kind.LINE:
			var rows := 1 if count <= 5 else 2
			var cols := int(ceil(float(count) / float(rows)))
			var y_center := float(rows - 1) * 0.5
			for i in range(count):
				var row := i / cols
				var col := i % cols
				var row_len := (count - row * cols) if (row + 1 == rows) else cols
				var x_center := float(row_len - 1) * 0.5
				out.append(Vector2((float(col) - x_center) * spacing, (float(row) - y_center) * spacing))

		Kind.WEDGE:
			var rows_placed := 0
			var rank := 0
			while out.size() < count:
				if rank == 0:
					out.append(Vector2.ZERO)
					rows_placed = 1
				else:
					var y := float(rank) * spacing * 0.92
					var x := float(rank) * spacing * 0.95
					out.append(Vector2(-x, y))
					if out.size() < count:
						out.append(Vector2(x, y))
					rows_placed = rank + 1
				rank += 1
			var y_shift := float(rows_placed - 1) * 0.46 * spacing
			for i in range(out.size()):
				out[i].y -= y_shift

		Kind.LOOSE:
			var loose := spacing * 1.32
			var cols := maxi(1, int(ceil(sqrt(float(count)))))
			var rows := int(ceil(float(count) / float(cols)))
			var y_center := float(rows - 1) * 0.5
			for i in range(count):
				var row := i / cols
				var col := i % cols
				var row_len := (count - row * cols) if (row + 1 == rows) else cols
				var x_center := float(row_len - 1) * 0.5
				var stagger := (loose * 0.45) if (row % 2 == 1) else 0.0
				out.append(Vector2((float(col) - x_center) * loose + stagger, (float(row) - y_center) * loose))

	return out
