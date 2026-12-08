class CreateInputs < ActiveRecord::Migration[8.1]
  def change
    create_table :inputs do |t|
      t.references :user, null: false, foreign_key: true
      t.integer :tax_year
      t.integer :employer_count
      t.boolean :has_other_income
      t.jsonb :monthly_payroll
      t.jsonb :extra_income

      t.timestamps
    end
  end
end
