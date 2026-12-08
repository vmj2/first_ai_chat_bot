class CreateUserInfos < ActiveRecord::Migration[8.1]
  def change
    create_table :user_infos do |t|
      t.references :user, null: false, foreign_key: true
      t.integer :tax_year
      t.integer :annual_income_clp
      t.integer :withheld_tax_clp
      t.integer :employer_count
      t.boolean :has_other_income

      t.timestamps
    end
  end
end
