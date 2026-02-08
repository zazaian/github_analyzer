namespace :avatars do
  desc "Download avatars for all actors missing them (respects batch limits)"
  task download: :environment do
    total = Actor.left_joins(:avatar_attachment)
                 .where(active_storage_attachments: { id: nil })
                 .where.not(avatar_url: nil)
                 .count

    puts "Found #{total} actors needing avatar downloads"
    puts "Running batch download job..."

    BatchAvatarDownloadJob.perform_now
    puts "Batch job queued individual downloads"
  end

  desc "Show avatar storage statistics"
  task stats: :environment do
    total_actors = Actor.count
    actors_with_avatars = Actor.joins(:avatar_attachment).distinct.count
    actors_without_avatars = total_actors - actors_with_avatars

    total_size = ActiveStorage::Blob
      .joins(:attachments)
      .where(active_storage_attachments: { record_type: "Actor", name: "avatar" })
      .sum(:byte_size)

    puts "Avatar Storage Statistics"
    puts "========================="
    puts "Total actors:          #{total_actors}"
    puts "With avatars:          #{actors_with_avatars}"
    puts "Without avatars:       #{actors_without_avatars}"
    puts "Total storage used:    #{number_to_human_size(total_size)}"
    puts "Max avatars allowed:   #{CleanupOldAvatarsJob::MAX_AVATARS}"
  end

  desc "Run cleanup to enforce storage limits"
  task cleanup: :environment do
    puts "Running avatar cleanup..."
    CleanupOldAvatarsJob.perform_now
    puts "Cleanup complete"
  end

  desc "Purge all stored avatars"
  task purge_all: :environment do
    count = ActiveStorage::Attachment.where(record_type: "Actor", name: "avatar").count
    print "This will delete #{count} avatars. Are you sure? (y/N) "
    confirm = $stdin.gets.chomp.downcase

    if confirm == "y"
      Actor.find_each do |actor|
        actor.avatar.purge if actor.avatar.attached?
      end
      puts "All avatars purged"
    else
      puts "Aborted"
    end
  end

  private

  def number_to_human_size(bytes)
    if bytes < 1024
      "#{bytes} B"
    elsif bytes < 1024 * 1024
      "#{(bytes / 1024.0).round(1)} KB"
    else
      "#{(bytes / (1024.0 * 1024.0)).round(1)} MB"
    end
  end
end
