# frozen_string_literal: true

require 'minitest/autorun'
require 'stringio'
require 'json'
require 'tempfile'
require_relative '../lib/ledger/cli'
require_relative '../lib/ledger/digest'

class LedgerTest < Minitest::Test
  CSV = "2026-01-05,rent,-900.00\n2026-01-31,sales,1200.50\n2026-02-01,sales,10.00\n"

  def ledger(*arguments, input: CSV)
    out = StringIO.new
    err = StringIO.new
    [Ledger::CLI.new(arguments, out:, err:, input: StringIO.new(input)).run, out.string, err.string]
  end

  def test_report
    assert_equal [0, "rent: -900.00\nsales: 1210.50\n", ''], ledger('report', '-')
  end

  def test_account_filter
    assert_equal [0, "rent: -900.00\n", ''], ledger('report', '-', '--account=rent')
  end

  def test_option_like_account_name
    input = "2026-01-01,--reserve,10.00\n"
    [%w[--account --reserve], %w[--account=--reserve]].each do |options|
      assert_equal [0, "--reserve: 10.00\n", ''], ledger('report', *options, '-', input:)
    end
  end

  def test_help_as_option_and_value
    status, help, err = ledger('--help')
    assert_equal [0, ''], [status, err]
    assert_equal [0, help, ''], ledger('report', '-', '--help')
    %w[--account --since --until --format].each { |name| assert_includes help, name }

    input = "2026-01-01,--help,10.00\n"
    [%w[--account --help], %w[--account=--help]].each do |options|
      assert_equal [0, "--help: 10.00\n", ''], ledger('report', *options, '-', input:)
    end
  end

  def test_errors
    assert_equal [2, '', "ledger: unknown option: --nope\n"], ledger('report', '--nope', '-')
    assert_equal [2, '', "ledger: -:1: invalid entry\n"], ledger('report', '-', input: "2026-02-30,rent,1.00\n")
  end

  def test_digest
    assert_equal "Balances this week\n\nrent: -900.00\n", Ledger::Digest.body(CSV, 'rent')
  end

  def test_monthly_json_combines_files_and_stdin
    Tempfile.create do |file|
      file.write("2026-01-01,sales,-0.51\n2026-01-31,fees,0.00\n2025-12-31,rent,1.00\n")
      file.flush
      result = ledger('report', '--since=2026-01-01', file.path, '--format', 'json', '-', '--until', '2026-01-31')
      expected = { since: '2026-01-01', until: '2026-01-31', balances: { rent: -90_000, sales: 119_999 } }
      assert_equal [0, JSON.generate(expected) + "\n", ''], result
    end
  end

  def test_last_options_win_and_equal_dates_are_inclusive
    result = ledger('report', '-', '--since', '2026-02-01', '--until=2026-01-01', '--format=json',
                    '--since=2026-01-31', '--until', '2026-01-31', '--format=text', '--account', 'sales')
    assert_equal [0, "sales: 1200.50\n", ''], result
  end

  def test_open_ranges_and_empty_json
    assert_equal [0, "sales: 10.00\n", ''], ledger('report', '--since', '2026-02-01', '-')
    result = ledger('report', '--account=sales', '-', '--until=2026-01-31', '--format=json')
    assert_equal [0, %({"since":null,"until":"2026-01-31","balances":{"sales":120050}}\n), ''], result
    empty = ledger('report', '-', '--format=json', input: "2024-02-29,a,0.01\n2024-02-29,a,-0.01\n")
    assert_equal [0, %({"since":null,"until":null,"balances":{}}\n), ''], empty
  end

  def test_invalid_options_and_excluded_rows
    [%w[--since 2026-02-29], %w[--until=2026-1-01], %w[--since=2026-01-01Z],
     %w[--since 2026-02-01 --until 2026-01-31], %w[--format csv], %w[--format=],
     %w[--format --help], %w[--since --help], %w[--until=--help],
     %w[--since], %w[--until], %w[--format]].each do |options|
      status, out, err = ledger('report', '-', *options)
      assert_equal [2, ''], [status, out], options.inspect
      refute_includes err, 'unknown option'
      assert_match(/\Aledger: [^\n]+\n\z/, err)
    end
    result = ledger('report', '-', '--since=2026-02-01', '--format=json', input: CSV + "2026-01-01,a,bad\n")
    assert_equal [2, '', "ledger: -:4: invalid entry\n"], result
  end
end
