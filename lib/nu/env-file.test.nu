#!/usr/bin/env nu

# ==================================================================================================
# Environment File Loader Tests
# ==================================================================================================

use std/assert
use std-rfc/str
use env-file.nu [load-env-file]

def load-temp-env [content: string]: nothing -> record {
  let dir = (mktemp -d)
  let file = ($dir | path join "test.env")
  $content | save --raw --force $file

  let result = try {
    {
      ok: true
      value: (load-env-file $file)
      msg: ""
    }
  } catch {|err|
    {
      ok: false
      value: {}
      msg: $err.msg
    }
  }

  rm -rf $dir
  if not $result.ok {
    error make {msg: $result.msg}
  }

  $result.value
}

def capture-load-error [file: path]: nothing -> record {
  try {
    load-env-file $file | ignore
    {
      failed: false
      msg: ""
    }
  } catch {|err|
    {
      failed: true
      msg: $err.msg
    }
  }
}

def "test parses valid environment files" [] {
  let cases = [
    {
      name: "basic_pairs"
      content: (
        "
        HOST=example.com
        PORT=8080
        "
        | str dedent
      )
      expected: {
        HOST: "example.com"
        PORT: "8080"
      }
    }
    {
      name: "empty_value"
      content: (
        "
        EMPTY=
        NON_EMPTY=ok
        "
        | str dedent
      )
      expected: {
        EMPTY: ""
        NON_EMPTY: "ok"
      }
    }
    {
      name: "values_with_equals"
      content: (
        "
        TOKEN=a=b==
        ENDPOINT=https://example.com?a=1&b=2
        "
        | str dedent
      )
      expected: {
        TOKEN: "a=b=="
        ENDPOINT: "https://example.com?a=1&b=2"
      }
    }
    {
      name: "quoted_values"
      content: (
        r#'
        DOUBLE="  inner spaces # hash = eq  "
        SINGLE='  inner spaces # hash = eq  '
        '#
        | str dedent
      )
      expected: {
        DOUBLE: "  inner spaces # hash = eq  "
        SINGLE: "  inner spaces # hash = eq  "
      }
    }
    {
      name: "empty_quoted_values"
      content: (
        r#'
        EMPTY_DQ=""
        EMPTY_SQ=''
        '#
        | str dedent
      )
      expected: {
        EMPTY_DQ: ""
        EMPTY_SQ: ""
      }
    }
    {
      name: "stray_single_quote_chars"
      content: (
        r#'
        STRAY_DQ="
        STRAY_SQ='
        '#
        | str dedent
      )
      expected: {
        STRAY_DQ: '"'
        STRAY_SQ: "'"
      }
    }
    {
      name: "mismatched_quotes"
      content: (
        r#'
        MIXED_DQ="value'
        MIXED_SQ='value"
        '#
        | str dedent
      )
      expected: {
        MIXED_DQ: "\"value'"
        MIXED_SQ: "'value\""
      }
    }
    {
      name: "trailing_whitespace_on_values"
      content: "UNQUOTED=val  \nDOUBLE=\"val\"  \t\nSINGLE='val'  \n"
      expected: {
        UNQUOTED: "val"
        DOUBLE: "val"
        SINGLE: "val"
      }
    }
    {
      name: "unquoted_inline_hash"
      content: (
        "
        SECRET=a#b
        WITH_SPACE=foo # not a comment
        "
        | str dedent
      )
      expected: {
        SECRET: "a#b"
        WITH_SPACE: "foo # not a comment"
      }
    }
    {
      name: "comments_and_blank_lines"
      content: (
        "# Leading comment\n"
        + "  # Indented comment\n"
        + "\n"
        + "FIRST=one\n"
        + "   \t  \n"
        + "SECOND=two\n"
      )
      expected: {
        FIRST: "one"
        SECOND: "two"
      }
    }
    {
      name: "whitespace_around_keys"
      content: "  KEY  =value\n\tTABBED\t=1\n"
      expected: {
        KEY: "value"
        TABBED: "1"
      }
    }
    {
      name: "duplicate_keys"
      content: (
        "
        KEY=first
        OTHER=keep
        KEY=second
        "
        | str dedent
      )
      expected: {
        KEY: "second"
        OTHER: "keep"
      }
    }
    {
      name: "crlf_line_endings"
      content: "FIRST=one\r\nSECOND=\"two\"\r\n"
      expected: {
        FIRST: "one"
        SECOND: "two"
      }
    }
    {
      name: "comments_only"
      content: (
        "
        # Only comments here
          # And an indented one

        "
        | str dedent
      )
      expected: {}
    }
  ]

  for case in $cases {
    let actual = (load-temp-env $case.content)
    assert equal $actual $case.expected $case.name
  }
}

def "test rejects empty and malformed environment files" [] {
  let cases = [
    {
      name: "empty_file"
      content: ""
      expected_error: "Environment file is empty:"
    }
    {
      name: "whitespace_only_file"
      content: "   \n\t\r\n  "
      expected_error: "Environment file is empty:"
    }
    {
      name: "line_missing_equals"
      content: (
        "
        VALID=1
        MISSING_SEPARATOR
        "
        | str dedent
      )
      expected_error: "Malformed line in environment file:"
    }
    {
      name: "empty_key"
      content: "=value\n"
      expected_error: "Malformed line in environment file:"
    }
    {
      name: "whitespace_only_key"
      content: "   =value\n"
      expected_error: "Malformed line in environment file:"
    }
  ]

  for case in $cases {
    let dir = (mktemp -d)
    let file = ($dir | path join "bad.env")
    $case.content | save --raw --force $file

    let result = (capture-load-error $file)
    rm -rf $dir

    assert $result.failed $case.name
    assert str contains $result.msg $case.expected_error $case.name
    assert str contains $result.msg $file $case.name
  }
}

def "test rejects unreadable environment files" [] {
  let dir = (mktemp -d)
  let missing_file = ($dir | path join "missing.env")
  let missing_result = (capture-load-error $missing_file)

  let invalid_utf8_file = ($dir | path join "invalid-utf8.env")
  0x[ff fe] | save --raw --force $invalid_utf8_file
  let invalid_utf8_result = (capture-load-error $invalid_utf8_file)

  rm -rf $dir

  assert $missing_result.failed "missing_file"
  assert str contains $missing_result.msg "Failed to read environment file:" "missing_file"
  assert str contains $missing_result.msg $missing_file "missing_file"

  assert $invalid_utf8_result.failed "invalid_utf8"
  assert str contains $invalid_utf8_result.msg "Failed to read environment file:" "invalid_utf8"
  assert str contains $invalid_utf8_result.msg $invalid_utf8_file "invalid_utf8"
}
