class Input < ApplicationRecord
  belongs_to :user
  has_many :chats, dependent: :destroy
  has_many :outputs

  validates :annual_taxable_income_clp, :annual_tax_withheld_clp,
            numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 2_000_000_000,
                            message: "debe ser un número entero entre 0 y 2.000.000.000" }
end