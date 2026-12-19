class Input < ApplicationRecord
  MAX_EMPLOYERS = 4
  MAX_WITHHELD_RATE = 0.4
  WITHHELD_TOO_HIGH = "no puede ser más del 40% de tu renta. Revisa que no hayas invertido los dos montos"
  NO_EMPLOYERS = "Ingresa los dos montos de al menos un empleador"
  TOO_MANY_EMPLOYERS = "Puedes ingresar hasta #{MAX_EMPLOYERS} empleadores"
  INCOMPLETE = "escribe la renta y el impuesto retenido como números enteros, sin puntos ni comas"

  belongs_to :user
  has_many :chats, dependent: :nullify
  has_many :outputs, dependent: :destroy

  before_update { throw :abort }

  validate :employers_are_complete
  validates :annual_taxable_income_clp, :annual_tax_withheld_clp,
            numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 2_000_000_000,
                            message: "debe ser un número entero entre 0 y 2.000.000.000" }
  validate :withheld_tax_is_possible

  def employers
    monthly_payroll || []
  end

  def employers=(rows)
    filled = rows.map { |row| row.to_h.transform_keys(&:to_s) }
                 .reject { |row| row["income"].blank? && row["withheld"].blank? }
    self.monthly_payroll = filled.map do |row|
      { "income" => to_amount(row["income"]), "withheld" => to_amount(row["withheld"]) }
    end
    self.employer_count = employers.size
    self.annual_taxable_income_clp = employers.sum { |row| row["income"].to_i }
    self.annual_tax_withheld_clp = employers.sum { |row| row["withheld"].to_i }
  end

  private

  def to_amount(value)
    Integer(value.to_s, 10, exception: false)
  end

  def employers_are_complete
    return if monthly_payroll.nil?
    return errors.add(:base, NO_EMPLOYERS) if employers.empty?
    return errors.add(:base, TOO_MANY_EMPLOYERS) if employers.size > MAX_EMPLOYERS

    employers.each_with_index do |row, index|
      problem = employer_problem(row)
      errors.add(:base, "Empleador #{index + 1}: #{problem}") if problem
    end
  end

  def employer_problem(row)
    income, withheld = row.values_at("income", "withheld")
    return INCOMPLETE if income.nil? || withheld.nil? || income.negative? || withheld.negative?
    return "el impuesto retenido #{WITHHELD_TOO_HIGH}" if withheld > income * MAX_WITHHELD_RATE

    nil
  end

  def withheld_tax_is_possible
    return if errors.any?
    return if annual_tax_withheld_clp <= annual_taxable_income_clp * MAX_WITHHELD_RATE

    errors.add(:annual_tax_withheld_clp, WITHHELD_TOO_HIGH)
  end
end
