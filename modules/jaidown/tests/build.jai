#import "Basic";
#import "String";
#import "File";
#import "Compiler";

#import,file "../build.jai";

build :: () {
    w := compiler_create_workspace();
    if !w {
        print("Workspace creation failed.\n");
        return;
    }

    options := get_build_options(w);

    options.output_type = .EXECUTABLE;
    options.output_executable_name = "run_tests";
    options.output_path = "run";

    import_path: [..]string;
    array_add(*import_path, ..options.import_path);
    array_add(*import_path, "../../");
    options.import_path = import_path;

    options.text_output_flags = 0;

    set_build_options(options, w);
    set_build_options_dc(.{do_output = false});

    make_directory_if_it_does_not_exist("run");

    compiler_begin_intercept(w);
    add_build_file(tprint("%main.jai", #filepath), w); 
    message_loop();
    compiler_end_intercept(w);
}

message_loop :: () {
    while true {
        message := compiler_wait_for_message();
        if !message break;

        if message.kind == {
        case .IMPORT;
            jaidown_handle_import(cast(*Message_Import, message));
        case .COMPLETE;
            break;
        }
    }
}

#run build();

main :: () {}
