class CreateGithubApiStates < ActiveRecord::Migration[8.1]
  def change
    create_table :github_api_states do |t|
      t.string :key, null: false
      t.string :last_etag
      t.integer :rate_limit_remaining
      t.integer :rate_limit_reset
      t.integer :poll_interval, default: 60

      t.timestamps
    end

    add_index :github_api_states, :key, unique: true
  end
end
