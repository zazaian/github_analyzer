class CreateActors < ActiveRecord::Migration[8.1]
  def change
    create_table :actors do |t|
      t.bigint :github_id
      t.string :login
      t.string :avatar_url
      t.string :url
      t.jsonb :raw_data
      t.datetime :enriched_at

      t.timestamps
    end
    add_index :actors, :github_id, unique: true
  end
end
