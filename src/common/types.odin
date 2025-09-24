package reagence_common

Game_Memory :: struct {
	is_initialized:         bool,
	permanent_storage_size: u64,
	permanent_storage:      rawptr,
}


Update_And_Render :: #type proc(memory: ^Game_Memory)
