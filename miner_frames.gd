extends AnimatedSprite2D
## 矿工使用 Pawn 的 Pickaxe 贴图；运行时把横条图切成 192x192 帧。

const FRAME_SIZE := 192

const IDLE_TEX := preload("res://graphics/player/Pawn_Idle_Pickaxe.png")
const RUN_TEX := preload("res://graphics/player/Pawn_Run_Pickaxe.png")
const MINE_TEX := preload("res://graphics/player/Pawn_Interact_Pickaxe.png")


func _ready() -> void:
	var frames := SpriteFrames.new()
	_build_animation(frames, "idle", IDLE_TEX, 8, 6.0, true)
	_build_animation(frames, "run", RUN_TEX, 6, 10.0, true)
	_build_animation(frames, "mine", MINE_TEX, 6, 9.0, true)
	sprite_frames = frames
	play("idle")


func _build_animation(frames: SpriteFrames, anim_name: String, texture: Texture2D, \
		count: int, fps: float, loop: bool) -> void:
	frames.add_animation(anim_name)
	frames.set_animation_speed(anim_name, fps)
	frames.set_animation_loop(anim_name, loop)
	for i in count:
		var atlas := AtlasTexture.new()
		atlas.atlas = texture
		atlas.region = Rect2(i * FRAME_SIZE, 0, FRAME_SIZE, FRAME_SIZE)
		frames.add_frame(anim_name, atlas)
