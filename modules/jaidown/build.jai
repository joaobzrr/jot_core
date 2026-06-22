#import "Basic";
#import "String";
#import "Compiler";

jaidown_handle_import :: (import_message: *Message_Import) {
    if import_message.module_name == "jaidown" {
        add_try_build_string(import_message);
    }
}

#scope_file

add_try_build_string :: (message: *Message) {
    add_build_string("Compiler :: #import \"Compiler\";", message.workspace, message);

    for 1..10 {
        returns_array:     [..]string;
        defaults_array:    [..]string;
        designators_array: [..]string;

        for 1..it {
            array_add(*returns_array, tprint("$T%", it));
            array_add(*defaults_array, tprint("T%", it));
            array_add(*designators_array, tprint("if it_index == %  T% = return_type;", it - 1, it));
        }

        returns := join(..returns_array, ", ");
        defaults := tprint("% = bool;", join(..defaults_array, ", "));
        designators := join(..designators_array, "\n        ");
        source := tprint(try_template, it, returns, defaults, designators);

        add_build_string(source, message.workspace, message);
    }
}

try_template :: #string HERE
try :: ($code: Code, lookahead := false) -> %2 #expand
#modify {
    proc_call_node := Compiler.compiler_get_nodes(code);
    if proc_call_node.kind != .PROCEDURE_CALL {
        Compiler.compiler_report("try() only supports procedure calls");
        return false;
    }
    proc_call := cast(*Compiler.Code_Procedure_Call, proc_call_node);

    proc_header := find_procedure_header(proc_call);
    assert(proc_header != null);

    if !proc_header.arguments.count {
        return false, "Procedure must have at least one parameter";
    }

    return_values := proc_header.returns;
    if return_values.count != %1 {
        return false, "Procedure must have at least one return value";
    }

    scanner_param_index := find_scanner_param_index(proc_header);
    if scanner_param_index == -1 {
        return false, "Procedure must have a *scanner parameter";
    }

    // TODO: Handle case where scanner argument has a default value.
    if scanner_param_index >= proc_call.arguments_sorted.count {
        return false, "Missing argument for *scanner parameter (default args unsupported)";
    }

    scanner_arg := proc_call.arguments_sorted[scanner_param_index];
    if scanner_arg.kind != .IDENT && scanner_arg.kind != .UNARY_OPERATOR && scanner_arg.kind != .CAST {
        return false, tprint("Argument to first parameter of type *scanner must be an identifier or a reference, but it is \\%", scanner_arg.kind);
    }

    // TODO: Should we check here that the argument type matches the
    // parameter type or should we let the compiler handle it?

    %3
    for return_values {
        return_type := Compiler.get_type(it.entry.type);
        %4
    }

    return true;
} {
    #insert -> string {
        return try_inner(code, lookahead);
    }
}

HERE
