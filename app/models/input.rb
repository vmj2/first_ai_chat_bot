class Input < ApplicationRecord
  MAX_WITHHELD_RATE = 0.4
  WITHHELD_TOO_HIGH = "no puede ser más del 40% de tu renta. Revisa que no hayas invertido los dos montos"

  belongs_to :user
  has_many :chats, dependent: :nullify
  has_many :outputs

  validates :annual_taxable_income_clp, :annual_tax_withheld_clp,
            numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 2_000_000_000,
                            message: "debe ser un número entero entre 0 y 2.000.000.000" }
  validate :withheld_tax_is_possible

  private

  def withheld_tax_is_possible
    return if errors.any?
    return if annual_tax_withheld_clp <= annual_taxable_income_clp * MAX_WITHHELD_RATE

    errors.add(:annual_tax_withheld_clp, WITHHELD_TOO_HIGH)
  end
end
