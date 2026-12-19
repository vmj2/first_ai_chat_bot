# Recalculate from confirmed inputs, never from a client-supplied balance.
# The report is a self-contained snapshot. A new version always gets a new Input.
class ProjectionReport
  class Invalid < StandardError; end

  MAX_CLP = 2_000_000_000
  MONTHS = %w[enero febrero marzo abril mayo junio julio agosto septiembre octubre noviembre diciembre].freeze
  INVESTMENTS = { "interest" => "intereses bancarios", "dividend" => "dividendos",
                  "gain" => "mayor valor afecto", "other" => "otras rentas afectas" }.freeze

  # Same rules as app/javascript/payroll.js. Sources in docs/proyeccion-renta.md.
  TABLES = {
    2025 => {
      utm: [67_429, 67_294, 68_034, 68_306, 68_648, 68_785, 68_923, 68_647, 69_265, 69_265, 69_542, 69_542],
      adjustment: [1036, 1026, 1022, 1016, 1014, 1012, 1017, 1008, 1007, 1003, 1003, 1000]
    },
    2026 => {
      utm: [69_751, 69_611, 69_889, 69_889, 70_588, 71_506, 71_649, 71_649, 71_721, 72_151, 72_440, 72_802],
      adjustment: [1050, 1046, 1046, 1036, 1023, 1021, 1022, 1021, 1014, 1010, 1006, 1000]
    }
  }.freeze
  # Ceiling in UTM (monthly) or UTA (annual), rate and deduction in thousandths.
  BRACKETS = [
    [13.5, 0, 0], [30, 40, 540], [50, 80, 1740], [70, 135, 4490],
    [90, 230, 11_140], [120, 304, 17_800], [310, 350, 23_320], [Float::INFINITY, 400, 38_820]
  ].freeze

  def self.call(user:, data:, source: nil, confirmations: [])
    new(data).save(user, source, confirmations)
  end

  def initialize(data)
    raise Invalid, "Revisa los datos del cálculo." unless data.is_a?(Hash)

    @data = data.deep_stringify_keys
    @annual, @year, @rows, @periods = @data.values_at("annual", "year", "rows", "periods")
    validate!
    @utm, @adjustments = TABLES.fetch(@year).values_at(:utm, :adjustment)
    @uta = @utm.last * 12
    wages, @investments = @rows.partition { |r| PayrollProjection::JOBS.include?(r["kind"]) }
    @employers = wages.sort_by { |r| r["month"] }.group_by { |r| r["payer"] }
    @income = @annual ? @annual.fetch("income") : 0
    @withheld = @annual ? @annual.fetch("withheld") : 0
  end

  def save(user, source, confirmations)
    unless confirmations.is_a?(Array) && confirmations.all? { |note| note.is_a?(String) }
      raise Invalid, "Revisa las confirmaciones del reporte."
    end

    totals = calculate
    if totals["adjusted"] > MAX_CLP || totals["credit"] > MAX_CLP
      raise Invalid, "La base anual o las retenciones y créditos superan el límite de $2.000.000.000."
    end

    Input.transaction do
      if source && !(source.is_a?(Input) && source.user_id == user.id && user.inputs.exists?(source.id))
        raise Invalid, "El reporte de origen no está disponible."
      end

      input = user.inputs.create!(
        tax_year: @year + 1, annual_taxable_income_clp: totals["adjusted"], annual_tax_withheld_clp: totals["credit"]
      )
      input.outputs.create!(
        tax_year: @year + 1,
        rules_version: @year == 2026 ? "Año tributario 2027 · Provisional" : "SII · Año tributario 2026",
        calculated_tax_clp: totals["annualTax"], withheld_tax_clp: totals["credit"],
        inputs_snapshot: {
          "scenario" => @data, "source_id" => source&.id, "totals" => totals,
          "assumptions" => assumptions(totals, source) + confirmations
        },
        breakdown: breakdown(totals["adjusted"])
      )
      input
    end
  end

  private

  def validate!
    unless PayrollProjection.valid?(@data.except("annual"))
      raise Invalid, "Revisa el año, los montos y los meses. Solo puede haber una base por empleador y mes."
    end
    unless @data.key?("annual")
      raise Invalid, "Agrega al menos un ingreso para calcular." if @rows.empty?
      return
    end

    unless @year == 2025 && @annual.is_a?(Hash) && @annual.keys.sort == %w[income withheld] &&
        @annual.values.all? { |value| PayrollProjection.integer?(value, 0..MAX_CLP) }
      raise Invalid, "Revisa los totales anuales actualizados de 2025."
    end
    if @rows.any? { |row| %w[salary rate].include?(row["kind"]) }
      raise Invalid, "No combines totales anuales de sueldo con liquidaciones o cambios mensuales."
    end
    if @rows.any? { |row| row["kind"] == "bonus" && row["tax"].nil? }
      raise Invalid, "Para agregar un bono al total anual indica la retención del bono, incluso si fue cero."
    end
  end

  def bracket(base, unit)
    BRACKETS.find { |limit, _, _| base <= limit * unit }
  end

  def tax(base, unit)
    _, rate, discount = bracket(base, unit)
    [(base * rate - unit * discount + 500).div(1000), 0].max
  end

  def breakdown(base)
    _, rate, discount = bracket(base, @uta)
    {
      "factor" => rate.fdiv(1000), "deduction" => (discount * @uta).fdiv(1000),
      "exempt_limit_clp" => @uta * 27 / 2, "utm" => @utm, "adjustment_per_thousand" => @adjustments
    }
  end

  def calculate
    @references = Hash.new { |hash, payer| hash[payer] = {} }
    months = (1..12).map { |month| monthly_totals(month) }
    interest = sum(@investments.select { |r| r["kind"] == "interest" }, "base")
    threshold = 20 * @utm.last
    wages = @income.positive? || months.any? { |m| m["receipts"].positive? && m["base"].positive? }
    eligible = wages && @data["onlyInterest"] && @investments.all? { |r| r["kind"] == "interest" }
    exempt = eligible && interest <= threshold ? interest : 0
    taxable = @investments.reject { |r| r["kind"] == "excluded" || (exempt.positive? && r["kind"] == "interest") }
    capital = sum(taxable, "base")
    credits = sum(taxable, "tax")
    adjusted = @income + sum(months, "adjusted") + capital
    credit = @withheld + sum(months, "credit") + credits
    annual_tax = tax(adjusted, @uta)
    {
      "months" => months, "annualTax" => annual_tax, "credit" => credit, "adjusted" => adjusted,
      "capital" => capital, "credits" => credits, "exempt" => exempt, "threshold" => threshold,
      "excluded" => sum(@investments, "base") - capital - exempt, "balance" => annual_tax - credit,
      "salary" => @income + sum(months, "base"), "observed" => @withheld + sum(months, "observed"),
      "projected" => sum(months, "projected"), "bonus" => sum(months, "bonus"),
      "receipts" => sum(months, "receipts"), "estimates" => sum(months, "estimates"),
      "overlap" => months.any? { |m| m["overlap"] }
    }
  end

  def sum(rows, key)
    rows.sum { |row| row.fetch(key) }
  end

  def monthly_totals(month)
    details = @employers.filter_map do |payer, entries|
      period = @periods.fetch(payer.to_s)
      employer_month(payer, entries, month) if month.between?(period["start"], period["end"])
    end
    totals = %w[base observed projected bonus receipts estimates].to_h { |key| [key, sum(details, key)] }
    factor = @adjustments[month - 1]
    totals.merge(
      "name" => MONTHS[month - 1].capitalize,
      "overlap" => details.count { |d| d["base"].positive? } > 1,
      "adjusted" => (totals["base"] * factor + 500).div(1000),
      "credit" => ((totals["observed"] + totals["projected"]) * factor + 500).div(1000)
    )
  end

  def employer_month(payer, entries, month)
    utm = @utm[month - 1]
    bonuses, salaries = entries.partition { |r| r["kind"] == "bonus" }
    # Only a payslip can be extrapolated to months before the first observation.
    reference = salaries.reverse_each.find { |r| r["month"] <= month }
    reference ||= salaries.first if salaries.first&.fetch("kind") == "salary"
    reference = nil unless @data["project"] || reference&.fetch("month") == month
    receipt = reference if reference && reference["kind"] == "salary" && reference["month"] == month
    regular = reference ? reference["base"] - reference["included"] : 0
    @references[payer][month] = reference if !receipt && reference
    base = receipt ? receipt["base"] : regular
    extras = bonuses.select { |r| r["month"] == month }
    known = extras.reject { |r| r["tax"].nil? }
    extra_base = sum(extras, "base")
    projected_bonus = tax(base + extra_base, utm) - tax(base + sum(known, "base"), utm)
    {
      "base" => base + extra_base, "bonus" => (receipt ? receipt["included"] : 0) + extra_base,
      "observed" => (receipt ? receipt["tax"] : 0) + sum(known, "tax"),
      "projected" => (receipt ? 0 : tax(base, utm)) + projected_bonus,
      "receipts" => receipt ? 1 : 0, "estimates" => !receipt && regular.positive? ? 1 : 0
    }
  end

  def assumptions(totals, source)
    notes = []
    notes << "Se tomó el reporte ##{source.id} como punto de partida y se recalculó esta versión." if source
    notes << "Se aplicó la escala general de residentes en Chile a los ingresos de #{@year}. No se consideraron deducciones adicionales."
    if @annual
      notes << "Se usaron #{clp(@income)} de sueldo y #{clp(@withheld)} de retención anual ya actualizados. No se distribuyeron entre meses ni se reajustaron otra vez."
    end
    notes.concat(payroll_notes(totals)) if @employers.any?
    notes.concat(investment_notes(totals)) if @investments.any?
    _, rate, discount = bracket(totals["adjusted"], @uta)
    percent = format("%g", rate / 10.0).tr(".", ",")
    notes << "La UTA equivale a 12 UTM de diciembre (#{clp(@uta)}). El tramo exento llega a #{clp(@uta * 27 / 2)}. Se aplicó una tasa de #{percent}% y una rebaja de #{clp((discount * @uta).fdiv(1000))}."
    notes << "El cálculo para el año tributario 2027 es provisional. Verifica la tabla y los factores definitivos del SII antes de declarar." if @year == 2026
    notes
  end

  def payroll_notes(totals)
    notes = []
    unless @annual
      @employers.keys.sort.each { |payer| notes.concat(employer_notes(payer)) }
      notes << "Se consideró solo el sueldo de los meses registrados." unless @data["project"]
      notes << "Se respetaron las retenciones informadas. Para estimar las restantes se usó la UTM de cada mes y se calculó el impuesto único por empleador."
      notes << "Coinciden ingresos de varios empleadores en al menos un mes. Se sumaron las rentas al calcular el impuesto anual." if totals["overlap"]
    end
    included = sum(@rows, "included")
    if included.positive?
      notes << "Los #{clp(included)} de bonos incluidos en las liquidaciones se contaron una sola vez. Se descontaron de la base regular proyectada."
    end
    bonuses = @rows.select { |r| r["kind"] == "bonus" }
    if bonuses.any?
      notes << "Se sumaron #{clp(sum(bonuses, "base"))} de bonos tributables adicionales en los meses indicados. Se asumió que no estaban incluidos en el sueldo."
      if bonuses.any? { |r| r["tax"].nil? }
        notes << "Para bonos sin retención informada se estimó el incremento del impuesto mensual de ese empleador al sumar el bono."
      end
    end
    adjustment = @year == 2026 ? "la corrección monetaria provisional de diciembre" : "los factores del SII para el año tributario 2026"
    notes << "Se actualizaron a diciembre los ingresos y las retenciones mensuales con #{adjustment}. Cada monto mensual se redondeó al peso."
    notes
  end

  def employer_notes(payer)
    if @employers.fetch(payer).all? { |row| row["kind"] == "bonus" }
      return ["Para el empleador #{payer} solo se incluyeron bonos. Se tomó una base de sueldo regular de $0."]
    end

    period = @periods.fetch(payer.to_s)
    notes = ["El período del empleador #{payer} abarca #{range_label(period["start"], period["end"])}."]
    @references[payer].keys.group_by { |m| @references[payer][m] }.each do |row, months|
      origin = row["kind"] == "salary" ? "la liquidación" : "el cambio de sueldo"
      ranges = months.slice_when { |a, b| b != a + 1 }.map { |group| range_label(group.first, group.last) }
      last = ranges.pop
      label = ranges.empty? ? last : "#{ranges.join(", ")} y #{last}"
      notes << "Para el empleador #{payer} se aplicó una base regular de #{clp(row["base"] - row["included"])} al mes en #{label}, según #{origin} de #{MONTHS[row["month"] - 1]}."
    end
    notes
  end

  def investment_notes(totals)
    notes = []
    amounts = @investments.group_by { |row| row["kind"] }.transform_values { |rows| sum(rows, "base") }
    if amounts["interest"]
      reason = if totals["exempt"].positive?
        "Se confirmó el supuesto de sueldos e intereses bancarios y se excluyeron #{clp(totals["exempt"])} de intereses."
      elsif amounts["interest"] > totals["threshold"]
        "Se superó el límite y se incluyó todo el interés bancario."
      else
        "Se incluyó todo el interés bancario porque no se confirmaron todas las condiciones para la exención."
      end
      notes << "El límite de 20 UTM de diciembre es #{clp(totals["threshold"])}. #{reason}"
    end
    classes = INVESTMENTS.filter_map do |kind, name|
      next if !amounts.key?(kind) || (kind == "interest" && totals["exempt"].positive?)
      "#{clp(amounts[kind])} de #{name}"
    end
    if classes.any?
      notes << "Se sumaron las bases anuales actualizadas del IGC por #{classes.join(", ")}. Se aplicaron #{clp(totals["credits"])} de créditos reembolsables informados."
    end
    notes << "Se excluyeron #{clp(totals["excluded"])} fuera del IGC y sus créditos. No se calcularon impuestos separados." if totals["excluded"].positive?
    notes
  end

  def range_label(first, last)
    first == last ? MONTHS[first - 1] : "#{MONTHS[first - 1]} a #{MONTHS[last - 1]}"
  end

  def clp(value)
    whole, cents = format("%.2f", value).split(".")
    amount = "$" + whole.reverse.scan(/.{1,3}/).join(".").reverse
    cents == "00" ? amount : "#{amount},#{cents}"
  end
end
