# Persist only confirmed numerical data. PDF text and calculated totals never
# belong to the annual report or the assistant's conversation history.
class PayrollProjection
  FIELDS = %w[year version project onlyInterest periods rows].sort.freeze
  ROW_FIELDS = %w[kind payer month base tax included].sort.freeze
  JOBS = %w[salary rate bonus].freeze
  KINDS = (JOBS + %w[interest dividend gain other excluded]).freeze

  def self.valid?(data)
    return false unless data.is_a?(Hash) && data.keys.sort == FIELDS
    return false unless [2025, 2026].include?(data["year"]) && data["year"].is_a?(Integer)
    return false unless integer?(data["version"], 0..2_000_000_000)
    return false unless %w[project onlyInterest].all? { |key| [true, false].include?(data[key]) }

    periods = data["periods"]
    rows = data["rows"]
    return false unless periods.is_a?(Hash) && periods.all? { |id, period| valid_period?(id, period) }
    return false unless rows.is_a?(Array) && rows.size <= 180
    return false unless rows.all? { |row| valid_row?(row, periods) }

    salaries = rows.select { |row| %w[salary rate].include?(row["kind"]) }
    salaries.uniq { |row| row.values_at("payer", "month") }.size == salaries.size
  end

  def self.valid_period?(id, period)
    id.match?(/\A[1-8]\z/) && period.is_a?(Hash) && period.keys.sort == %w[end start] &&
      integer?(period["start"], 1..12) && integer?(period["end"], period["start"]..12)
  end

  def self.valid_row?(row, periods)
    return false unless row.is_a?(Hash) && row.keys.sort == ROW_FIELDS
    kind, base, included, tax, payer, month = row.values_at("kind", "base", "included", "tax", "payer", "month")
    return false unless KINDS.include?(kind) && integer?(base, 0..2_000_000_000)
    return false unless integer?(included, 0..base) && (kind == "salary" || (included.zero? && base.positive?))
    return false unless integer?(tax, 0..2_000_000_000) || (tax.nil? && %w[bonus rate].include?(kind))
    return payer.eql?(0) && month.eql?(0) unless JOBS.include?(kind)

    period = periods[payer.to_s]
    integer?(payer, 1..8) && period && integer?(month, period["start"]..period["end"])
  end

  def self.integer?(value, range)
    value.is_a?(Integer) && range.cover?(value)
  end
end
