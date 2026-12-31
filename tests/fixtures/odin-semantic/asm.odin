package sample

add :: asm(a: i32, b: i32) -> (r: i32) {
	mov r, a
	add r, b
}

clamp :: asm(value: i32) -> (r: i32) [floor: i32 = %ecx, value -> r, #pure] {
	xor floor, floor
	cmp r, floor
	cmovl r, floor
}

spin :: asm(count: u64) [#volatile, #clobber %rax] {
.loop:
	mov %rax, [%rsp + count*8 - 16]:u64
	dec count
	jnz .loop
}

total :: asm { add, clamp }

pick :: proc(value: i32) -> i32 {
	chosen := asm { add, clamp where true }
	_ = chosen

	asm() { nop }()

	return add(value, value)
}
