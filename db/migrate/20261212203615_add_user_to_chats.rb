class AddUserToChats < ActiveRecord::Migration[8.1]
  def up
    add_reference :chats, :user, foreign_key: true

    execute <<~SQL
      UPDATE chats
      SET user_id = inputs.user_id
      FROM inputs
      WHERE chats.input_id = inputs.id
    SQL

    change_column_null :chats, :user_id, false
    change_column_null :chats, :input_id, true
  end

  def down
    if select_value("SELECT COUNT(*) FROM chats WHERE input_id IS NULL").to_i.positive?
      raise ActiveRecord::IrreversibleMigration,
            "Hay conversaciones sin datos fiscales; no se puede restaurar el requisito de input."
    end

    change_column_null :chats, :input_id, false
    remove_reference :chats, :user, foreign_key: true
  end
end