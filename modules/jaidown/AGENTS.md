# Testing Instructions

## Running Tests

### Run all tests
```bash
jai-linux tests/build.jai && tests/run/run_tests
```

### Run only spec tests
```bash
jai-linux tests/build.jai && tests/run/run_tests -run=spec
```

### Run only custom tests
```bash
jai-linux tests/build.jai && tests/run/run_tests -run=custom
```

### Run a specific test (example: test 18)
```bash
jai-linux tests/build.jai && tests/run/run_tests -run=spec 18
```

### See debug output for a specific test
```bash
jai-linux tests/build.jai && tests/run/run_tests -run=spec -debug 18
```

## Finding Test Source Markdown

Test sources are in `tests/data/CommonMark_Spec.txt`. The tests are not numbered in the file - you need to count examples from the beginning.

Each example is enclosed in backtick fences like this:
```
```````````````````````````````` example
[markdown source here]
.
[expected HTML output]
````````````````````````````````
```

To find Example N:
1. Open `tests/data/CommonMark_Spec.txt`
2. Search for the Nth occurrence of the pattern `` ```` example`` (with many backticks)
3. The markdown source is between that line and the `.` separator

For example, to find Example 5, you would look for the 5th `` ```` example`` marker from the start of the file.
