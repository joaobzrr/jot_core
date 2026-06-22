UNICODE_SURROGATE_START  :: 0xD800;
UNICODE_SURROGATE_END    :: 0xE000;
UNICODE_REPLACEMENT_CHAR :: 0xFFFD;
UNICODE_MAX_CODEPOINT    :: 0x110000;

unicode_is_any :: inline (cp: u32, chars: string) -> bool {
    for chars if cp == it return true;
    return false;
}

unicode_is_space :: (cp: u32) -> bool {
    return cp == 9    || cp == 10   ||
           cp == 12   || cp == 13   ||
           cp == 32   || cp == 160  || cp == 5760 || (cp >= 8192 && cp <= 8202) ||
           cp == 8239 || cp == 8287 || cp == 12288;
}
