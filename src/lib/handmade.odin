package reagence_lib

import "../common"

Game_State :: struct {}

@(export)
update_and_render: common.Update_And_Render : proc(memory: ^common.Game_Memory) {
	assert(size_of(Game_State) <= memory.permanent_storage_size)

	game_state := cast(^Game_State)memory.permanent_storage
	if !memory.is_initialized {
		_ = game_state
	}
}
