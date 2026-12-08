class CreateTaxReports < ActiveRecord::Migration[8.1]
  def change
    create_table :tax_reports do |t|
      t.references :chat, null: false, foreign_key: true
      t.integer :tax_year
      t.jsonb :inputs_snapshot
      t.string :calculation_version
      t.integer :calculated_tax_clp
      t.integer :withheld_tax_clp
      t.jsonb :breakdown

      t.timestamps
    end
  end
end
