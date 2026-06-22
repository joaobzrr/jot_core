#import "Basic";
#import "File";
#import "File_Utilities";
#import "Pool";
#import "Sort";
#import "String";

Jaidown :: #import "jaidown";

RED    :: "\e[31m";
GREEN  :: "\e[32m";
YELLOW :: "\e[33m";
RESET  :: "\e[0m";

Example :: struct {
    markdown: string;
    expected: string;
    filename: string;
}

Test_Result :: struct {
    category_name: string;
    passed: int;
    failed: int;
    expected_failures: int;
}

split_marker :: "<<<SPLIT>>>\n";

parse_example_file :: (filepath: string) -> Example {
    content, success := read_entire_file(filepath);
    assert(success, "Failed to read file: %", filepath);

    split_idx := find_index_from_left(content, split_marker);
    assert(split_idx >= 0, "Missing split marker in file: %", filepath);

    example: Example;
    example.filename = filepath;
    example.markdown = slice(content, 0, split_idx);

    // After split marker, skip the newline
    expected_start := split_idx + split_marker.count;
    example.expected = slice(content, expected_start, content.count - expected_start);

    return example;
}

run_test_category :: (category_dir: string, parser_config: *Jaidown.Parser_Config, renderer: *Jaidown.Renderer, category_name: string) -> Test_Result {
    result: Test_Result;
    result.category_name = category_name;

    print("\n=== % Tests ===\n", category_name);

    // Check if directory exists
    if !file_exists(category_dir) {
        print("Warning: Directory not found: %\n", category_dir);
        return result;
    }

    // Get all .txt files
    files := file_list(category_dir, recursive = false);
    defer array_free(files);

    // Sort files for consistent ordering
    quick_sort(files, compare_strings);

    test_pool: Pool;
    set_allocators(*test_pool);
    test_allocator := Allocator.{pool_allocator_proc, *test_pool};

    test_builder: String_Builder;
    test_builder.allocator = test_allocator;

    for filepath: files {
        if !ends_with(filepath, ".txt") continue;

        // Extract just the filename from the full path
        filename_start := find_index_from_right(filepath, #char "/");
        if filename_start < 0 filename_start = -1;
        display_name := slice(filepath, filename_start + 1, filepath.count - filename_start - 1);

        example := parse_example_file(filepath);

        doc := Jaidown.parse(parser_config, example.markdown,, test_allocator);
        Jaidown.render(renderer, *test_builder, doc);

        got := builder_to_string(*test_builder);
        if got == example.expected {
            result.passed += 1;
            print("%PASSED% %\n", GREEN, RESET, display_name);
        } else {
            result.failed += 1;
            print("%FAILED% %\n", RED, RESET, display_name);
        }

        reset(*test_pool);
    }

    return result;
}

main :: () {
    base_dir := "tests/conversion_tests";

    // Check if base directory exists
    if !file_exists(base_dir) {
        print("Error: Examples directory not found: %\n", base_dir);
        exit(1);
    }

    results: [3] Test_Result;

    // Run spec tests with default configuration
    spec_parser_config: Jaidown.Parser_Config;
    spec_renderer: Jaidown.Renderer;
    results[0] = run_test_category(tprint("%/%", base_dir, "spec"), *spec_parser_config, *spec_renderer, "Spec");

    // Run custom tests with default configuration
    custom_parser_config: Jaidown.Parser_Config;
    custom_renderer: Jaidown.Renderer;
    results[1] = run_test_category(tprint("%/%", base_dir, "custom"), *custom_parser_config, *custom_renderer, "Custom");

    // Run sourcepos tests (expected to fail for now)
    sourcepos_parser_config: Jaidown.Parser_Config;
    sourcepos_renderer: Jaidown.Renderer;
    sourcepos_renderer.sourcepos = true;
    results[2] = run_test_category(tprint("%/%", base_dir, "sourcepos"), *sourcepos_parser_config, *sourcepos_renderer, "Sourcepos");

    // Calculate totals
    total_passed := 0;
    total_failed := 0;
    total_expected_failures := 0;

    for results {
        total_passed += it.passed;
        total_failed += it.failed;
        total_expected_failures += it.expected_failures;
    }

    total_tests := total_passed + total_failed;
    percentage := ifx total_tests > 0 then (total_passed / cast(float, total_tests)) * 100.0 else 0.0;

    // Print summary
    print("\n");
    print("========================================\n");
    print("           TEST SUMMARY                 \n");
    print("========================================\n");
    print("\n");

    for results {
        category_total := it.passed + it.failed;
        category_percentage := ifx category_total > 0 then (it.passed / cast(float, category_total)) * 100.0 else 0.0;

        print("%: %/% (%)", it.category_name, it.passed, category_total, formatFloat(category_percentage, trailing_width = 1, zero_removal = .NO));
        if it.expected_failures > 0 {
            print(" [% expected failures]", it.expected_failures);
        }
        print("\n");
    }

    print("\n");
    print("----------------------------------------\n");
    print("OVERALL: %/% (%)", total_passed, total_tests, formatFloat(percentage, trailing_width = 1, zero_removal = .NO));
    if total_expected_failures > 0 {
        print(" [% expected failures]", total_expected_failures);
    }
    print("\n");
    print("----------------------------------------\n");
}
