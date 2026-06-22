header_info: Generate.Header_Info;
success := true;

build :: () {
    w := compiler_create_workspace("jot_core");

    options := get_build_options(w);
    copy_commonly_propagated_fields(get_build_options(), *options);

    options.output_executable_name = "libjot_core";
    options.output_type = .DYNAMIC_LIBRARY;
    options.output_path = "out";
    options.runtime_support_definitions = .OMIT;
    options.text_output_flags = 0;

    import_path: [..]string;
    array_add(*import_path, ..options.import_path);
    array_add(*import_path, "modules");
    options.import_path = import_path;

    set_build_options(options, w);
    set_build_options_dc(.{do_output=false});

    compiler_begin_intercept(w);
    add_build_file("src/abi.jai", w);
    message_loop();
    compiler_end_intercept(w);

    if !success return;

    header_path := tprint("%/out/jot_core.h", #filepath);
    success = Generate.generate_header(*header_info, header_path);
    if !success {
        compiler_report("Couldn't generate C header file");
        return;
    }

    ffi_header_path := tprint("%/out/jot_core_ffi.h", #filepath);
    success = build_ffi_header(header_path, ffi_header_path);
    if !success {
        compiler_report("Couldn't generate FFI header file");
        return;
    }
}

message_loop :: () {
    while true {
        message := compiler_wait_for_message();
        if !message break;

        Generate.handle_message(*header_info, message);

        if message.kind == {
        case .IMPORT;
            import_msg := cast(*Message_Import, message);
            if import_msg.module_name == "jaidown" {
                jaidown_handle_import(import_msg);
            }
        case .COMPLETE;
            complete := cast(*Message_Complete, message);
            if complete.error_code != .NONE {
                success = false;
            }
            break;
        }
    }
}

build_ffi_header :: (source_path: string, dest_path: string) -> bool {
    content, ok := read_entire_file(source_path);
    if !ok {
        compiler_report(tprint("Could not read C header file: %", source_path));
        return false;
    }

    builder: String_Builder;

    // ASSUMPTION: The header only uses conditional directives for a single extern "C" guard.
    // generate_c_header.jai only emits #ifdef __cplusplus in its hardcoded template.
    // If this assumption is violated, we fail the build rather than silently produce broken output.
    Cpp_State :: enum { OUTSIDE; SKIP; KEEP; }
    cpp_state := Cpp_State.OUTSIDE;

    for line: split(content, "\n") {
        trimmed := trim_left(line, " \t");

        if begins_with(trimmed, "#ifdef __cplusplus") {
            if cpp_state != .OUTSIDE {
                compiler_report("Nested #ifdef __cplusplus in C header. FFI generator only handles a single extern-C guard.");
                return false;
            }
            cpp_state = .SKIP;
            continue;
        }

        if begins_with(trimmed, "#else") {
            if cpp_state == .SKIP {
                cpp_state = .KEEP;
                continue;
            }
            compiler_report("Unexpected #else in C header.");
            return false;
        }

        if begins_with(trimmed, "#endif") {
            if cpp_state != .OUTSIDE {
                cpp_state = .OUTSIDE;
                continue;
            }
            compiler_report("Unexpected #endif in C header.");
            return false;
        }

        if cpp_state == .SKIP continue;

        if begins_with(trimmed, "#") {
            if begins_with(trimmed, "#include") continue;
            compiler_report(tprint("Unsupported preprocessor directive in C header: %", trimmed));
            return false;
        }

        // LuaJIT has built-in bool; don't redefine it
        if begins_with(trimmed, "typedef s8") && contains(trimmed, "bool") continue;
        if begins_with(trimmed, "const bool") continue;

        // LuaJIT accepts Lua strings for const pointer parameters
        modified := line;
        modified = replace(modified, "u8 *", "const u8 *");
        modified = replace(modified, "s8 *", "const s8 *");
        print_to_builder(*builder, "%\n", modified);
    }

    ok = write_entire_file(dest_path, *builder);
    if !ok {
        compiler_report(tprint("Could not write FFI header file: %", dest_path));
        return false;
    }

    return true;
}

#run build();

main :: () {}

#import "Basic";
#import "Compiler";
#import "File";
Generate :: #import "generate_c_header";
#import "String";

#load "modules/jaidown/build.jai";
