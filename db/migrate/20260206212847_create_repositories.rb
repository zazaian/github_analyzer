class CreateRepositories < ActiveRecord::Migration[8.1]
  def change
    create_table :repositories do |t|
      t.bigint :github_id
      t.string :name
      t.string :url
      t.jsonb :raw_data
      t.datetime :enriched_at

      t.timestamps
    end
    add_index :repositories, :github_id, unique: true
  end
end
