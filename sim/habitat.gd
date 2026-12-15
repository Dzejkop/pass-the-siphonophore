extends RefCounted
## Project bodies onto the same habitat geometry used by the renderer.

const LOW := 0
const MID := 1
const HIGH := 2
const REEF := [
	Vector3(-760, -435, 131), Vector3(-622, -515, 86),
	Vector3(-854, 455, 157), Vector3(-690, 568, 105),
	Vector3(-372, 662, 126), Vector3(-112, -625, 150),
	Vector3(435, -428, 113), Vector3(494, -557, 87), Vector3(630, 464, 122),
	Vector3(540, 600, 94), Vector3(888, -638, 107),
	Vector3(1138, -590, 160), Vector3(1312, -620, 189),
	Vector3(1500, -533, 108), Vector3(1700, -629, 201),
	Vector3(1210, 590, 174), Vector3(1400, 650, 178),
	Vector3(1545, 552, 132), Vector3(1710, 592, 173),
	Vector3(2080, -506, 129), Vector3(2265, -612, 168),
	Vector3(2350, 498, 162), Vector3(2477, 342, 98),
	Vector3(2900, -235, 116), Vector3(3060, -276, 83),
	Vector3(3240, 515, 170)
]

static func outside(point: Vector2, center: Vector2, distance: float) -> Vector2:
	var offset := point - center
	if offset.length_squared() >= distance * distance:
		return point
	return center + (offset.normalized() if not offset.is_zero_approx() else Vector2.RIGHT) * distance


static func terrain(rocks: Array, pos: Vector2, radius: float) -> Vector2:
	for obstacle: Vector3 in rocks:
		pos = outside(pos, Vector2(obstacle.x, obstacle.y), obstacle.z + radius)
	return pos.clamp(Vector2(-1050 + radius, -720 + radius), Vector2(3300 - radius, 720 - radius))
