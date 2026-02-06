class CreatePushEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :push_events do |t|
      t.string :github_event_id
      t.bigint :push_id
      t.references :actor, null: false, foreign_key: true
      t.references :repository, null: false, foreign_key: true
      t.string :ref
      t.string :head
      t.string :before
      t.jsonb :raw_payload
      t.datetime :github_created_at

      t.timestamps
    end
    add_index :push_events, :github_event_id, unique: true
  end
end
