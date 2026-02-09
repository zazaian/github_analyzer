class AddAvatarFailedAtToActors < ActiveRecord::Migration[8.1]
  def change
    add_column :actors, :avatar_failed_at, :datetime
  end
end
