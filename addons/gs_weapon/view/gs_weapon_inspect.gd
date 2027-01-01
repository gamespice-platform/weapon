extends RefCounted

## The default keys of the look-over a first-person weapon plays on inspect. By path, no `class_name`. Its clock,
## cancel fade and blend run in GameSpice Sim with the rest of the view pose.

## Lifted and turned so the left side and the top come to the eye (0.16-0.42), across to show the right
## side (0.56-0.86), back into the hand. Never toward the eye, so a long gun's stock keeps its distance
## from the near plane. Rows are [time, position metres, rotation degrees].
const KEYS := [
	[0.0, Vector3.ZERO, Vector3.ZERO],
	[0.16, Vector3(-0.03, 0.03, -0.02), Vector3(6.0, 14.0, -30.0)],
	[0.42, Vector3(-0.04, 0.036, -0.03), Vector3(8.0, 18.0, -44.0)],
	[0.56, Vector3(-0.015, 0.02, -0.03), Vector3(3.0, 4.0, -8.0)],
	[0.72, Vector3(0.015, 0.012, -0.02), Vector3(-3.0, -9.0, 28.0)],
	[0.86, Vector3(0.016, 0.006, -0.012), Vector3(-2.0, -8.0, 25.0)],
	[1.0, Vector3.ZERO, Vector3.ZERO],
]
