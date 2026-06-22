Context_Key :: #type,distinct s64;

#no_reset context_key_count := cast(Context_Key, 0);

register_context_key :: () -> Context_Key #compile_time {
    context_key_count += 1;
    return context_key_count;
}

context_get :: (parser: *Parser, key: Context_Key, $T: Type) -> *T {
    assert(key != 0, "Unitialized Context Key");
    if !parser.store_valid[key] return null;
    return cast(*T, parser.store[key]);
}

context_create :: (parser: *Parser, key: Context_Key, $T: Type) -> *T {
    assert(key != 0, "Unitialized Context Key");

    if parser.store[key] {
        value := cast(*T, parser.store[key]);
        if !parser.store_valid[key]  value.* = .{};
        parser.store_valid[key] = true;
        return value;
    }

    new_value := New(T,, parser.allocator);
    parser.store[key] = cast(*void, new_value);
    parser.store_valid[key] = true;
    return new_value;
}

context_clear :: (parser: *Parser, key: Context_Key) {
    assert(key != 0, "Unitialized Context Key");
    parser.store_valid[key] = false;
}
