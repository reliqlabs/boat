class_name Rig

const SAIL := 0
const FOIL := 1
const POLAR_DEG := [0.0, 5.0, 10.0, 15.0, 20.0, 27.0, 35.0, 50.0, 60.0, 75.0, 90.0]
const POLAR_CL := [0.0, 0.45, 0.95, 1.30, 1.45, 1.50, 1.30, 1.00, 0.80, 0.45, 0.05]
const POLAR_CD := [0.05, 0.06, 0.10, 0.17, 0.27, 0.38, 0.55, 0.85, 1.00, 1.20, 1.28]


# Angle a free flag would trail at, measured from local +Z toward +X.
static func flag_angle(flow: Vector3) -> float:
	return atan2(flow.x, flow.z)


# flow is the fluid velocity relative to the plate. Input and result are in boat-local axes.
static func plate_force(flow: Vector3, chord_angle: float, area: float, rho: float, kind: int) -> Vector3:
	var w := Vector3(flow.x, 0.0, flow.z)
	var v := w.length()
	if v < 0.05:
		return Vector3.ZERO
	w /= v
	var aa := absf(wrapf(atan2(w.x, w.z) - chord_angle, -PI, PI))
	if aa > PI / 2.0:
		aa = PI - aa
	var cl: float
	var cd: float
	if kind == FOIL:
		cl = 1.2 * sin(2.0 * aa)
		cd = 0.02 + 1.2 * sin(aa) * sin(aa)
	else:
		var deg := rad_to_deg(aa)
		var i := 1
		while i < POLAR_DEG.size() - 1 and deg > POLAR_DEG[i]:
			i += 1
		var t: float = inverse_lerp(POLAR_DEG[i - 1], POLAR_DEG[i], deg)
		cl = lerpf(POLAR_CL[i - 1], POLAR_CL[i], t)
		cd = lerpf(POLAR_CD[i - 1], POLAR_CD[i], t)
	var n := Vector3(cos(chord_angle), 0.0, -sin(chord_angle))
	if n.dot(w) < 0.0:
		n = -n
	var lift := n - w * n.dot(w)
	lift = lift.normalized() if lift.length() > 1e-4 else Vector3.ZERO
	return (lift * cl + w * cd) * 0.5 * rho * v * v * area
