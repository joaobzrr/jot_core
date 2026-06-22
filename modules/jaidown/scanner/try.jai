saved_scanner_var_name :: "__saved";

try_inner :: ($code: Code, lookahead: bool) -> string #expand {
    return #run -> string {
        proc_call_node, expressions := Compiler.compiler_get_nodes(code);
        proc_call := cast(*Compiler.Code_Procedure_Call, proc_call_node);

        proc_header := find_procedure_header(proc_call);
        assert(proc_header != null);

        proc_name: string;
        {
            builder: String_Builder;
            Program_Print.print_expression(*builder, proc_call.procedure_expression);
            proc_name = builder_to_string(*builder);
        }

        scanner_param_index := find_scanner_param_index(proc_header);
        scanner_param := proc_header.arguments[scanner_param_index]; 

        scanner_arg_node := proc_call.arguments_sorted[scanner_param_index];
        should_deref := scanner_arg_node.kind != .UNARY_OPERATOR;

        scanner_arg_ident_node: *Compiler.Code_Node;
        if scanner_arg_node.kind == {
        case .UNARY_OPERATOR;
            scanner_arg_ident_node = cast(*Compiler.Code_Unary_Operator, scanner_arg_node).subexpression;
        case .CAST;
            scanner_arg_ident_node = cast(*Compiler.Code_Cast, scanner_arg_node).expression;
        case .IDENT;
            scanner_arg_ident_node = scanner_arg_node;
        }

        assert(scanner_arg_ident_node.kind == .IDENT);
        scanner_arg_ident := cast(*Compiler.Code_Ident, scanner_arg_ident_node);

        builder: String_Builder;

        // Save scanner temporarily
        print_to_builder(*builder, "% := `%", saved_scanner_var_name, scanner_arg_ident.name);
        if should_deref append(*builder, ".*");
        append(*builder, ";\n");

        // Assign return vars
        return_values := proc_header.returns;
        for proc_header.returns {
            print_to_builder(*builder, "ret%", it_index + 1);
            if it_index < return_values.count - 1 {
                append(*builder, ", ");
            } else {
                append(*builder, " := ");
            }
        }

        // Emit call
        print_to_builder(*builder, "`%(", proc_name);
        for arg: proc_call.arguments_sorted { 
            if arg != scanner_arg_node {
                modify_scope_of_idents(arg);
                Program_Print.print_expression(*builder, arg);
            } else {
                if !should_deref append(*builder, "*");
                print_to_builder(*builder, "`%", scanner_arg_ident.name);
            }

            if it_index < proc_call.arguments_sorted.count - 1 {
                append(*builder, ", ");
            }
        }
        append(*builder, ");\n");

        // Restore scanner
        if !lookahead print_to_builder(*builder, "if !ret%  ", return_values.count);
        print_to_builder(*builder, "`%", scanner_arg_ident.name);
        if should_deref append(*builder, ".*");
        print_to_builder(*builder, " = %;\n", saved_scanner_var_name);

        // Return
        append(*builder, "return ");
        for 1..return_values.count {
            print_to_builder(*builder, "ret%", it);
            if it < return_values.count {
                append(*builder, ", ");
            } else {
                append(*builder, ";\n");
            }
        }

        return builder_to_string(*builder);
    };
}

find_procedure_header :: (call: *Compiler.Code_Procedure_Call) -> *Compiler.Code_Procedure_Header {
    resolved_procedure_expression := call.resolved_procedure_expression;

    if resolved_procedure_expression.kind == {
    case .PROCEDURE_HEADER;
        return cast(*Compiler.Code_Procedure_Header, resolved_procedure_expression);
    case .BINARY_OPERATOR;
        bin_op := cast(*Compiler.Code_Binary_Operator, resolved_procedure_expression);
        assert(bin_op.operator_type == #char ".");

        field_ident := cast(*Compiler.Code_Ident, bin_op.right);
        field_type  := cast(*Compiler.Code_Type_Instantiation, field_ident.resolved_declaration.type_inst.type_valued_expression);

        return cast(*Compiler.Code_Procedure_Header, field_type.type_directive_target.type_valued_expression);
    case;
        return null;
    };
}

modify_scope_of_idents :: (node: *Compiler.Code_Node) {
    if node.kind == {
    case .BINARY_OPERATOR;
        bin_op := cast(*Compiler.Code_Binary_Operator, node);

        modify_scope_of_idents(bin_op.left);
        if bin_op.operator_type != #char "." {
            modify_scope_of_idents(bin_op.right);
        }
    case .UNARY_OPERATOR;
        unary_op := cast(*Compiler.Code_Unary_Operator, node);
        ident := cast(*Compiler.Code_Ident, unary_op.subexpression);
        ident.flags |= .HAS_SCOPE_MODIFIER;
    case .IDENT;
        ident := cast(*Compiler.Code_Ident, node);
        ident.flags |= .HAS_SCOPE_MODIFIER;
    }
}

find_scanner_param_index :: (header: *Compiler.Code_Procedure_Header) -> s64 {
    scanner_types :: string.["Block_Scanner", "Inline_Scanner"];

    for arg, arg_index: header.arguments {
        if arg.type_inst.result.type != .POINTER continue;

        for scanner_types {
            if Compiler.is_subclass_of(arg.type_inst.pointer_to.result, it, false) {
                return arg_index;
            }
        }
    }

    return -1;
}

#scope_file

Compiler :: #import "Compiler";
Program_Print :: #import "Program_Print";
