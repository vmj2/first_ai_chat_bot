class AddAnnualTaxFieldsAndLinkReports < ActiveRecord::Migration[8.1]
  def change
    add_column :inputs, :annual_taxable_income_clp, :bigint
    add_column :inputs, :annual_tax_withheld_clp, :bigint

    add_reference :outputs, :input, null: false, foreign_key: true
    change_column_null :outputs, :chat_id, true
  end
end
