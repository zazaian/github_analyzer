require "test_helper"

class BatchAvatarDownloadJobTest < ActiveJob::TestCase
  test "enqueues download jobs for actors without avatars" do
    # Create actors with avatar_urls but no attached avatars
    actors = 3.times.map do |i|
      Actor.create!(
        github_id: 1000 + i,
        login: "user#{i}",
        avatar_url: "https://avatars.githubusercontent.com/u/#{1000 + i}?v=4"
      )
    end

    assert_enqueued_jobs 3, only: DownloadAvatarJob do
      BatchAvatarDownloadJob.perform_now
    end
  end

  test "limits batch size to BATCH_SIZE" do
    # Create more actors than the batch size
    10.times do |i|
      Actor.create!(
        github_id: 2000 + i,
        login: "batch_user#{i}",
        avatar_url: "https://avatars.githubusercontent.com/u/#{2000 + i}?v=4"
      )
    end

    # Should only enqueue BATCH_SIZE jobs
    assert_enqueued_jobs BatchAvatarDownloadJob::BATCH_SIZE, only: DownloadAvatarJob do
      BatchAvatarDownloadJob.perform_now
    end
  end

  test "skips actors without avatar_url" do
    Actor.create!(github_id: 3001, login: "no_avatar", avatar_url: nil)
    Actor.create!(
      github_id: 3002,
      login: "has_avatar",
      avatar_url: "https://avatars.githubusercontent.com/u/3002?v=4"
    )

    assert_enqueued_jobs 1, only: DownloadAvatarJob do
      BatchAvatarDownloadJob.perform_now
    end
  end

  test "skips actors that already have avatars attached" do
    actor = Actor.create!(
      github_id: 4001,
      login: "already_has",
      avatar_url: "https://avatars.githubusercontent.com/u/4001?v=4"
    )

    actor.avatar.attach(
      io: StringIO.new("fake image"),
      filename: "avatar.png",
      content_type: "image/png"
    )

    assert_no_enqueued_jobs only: DownloadAvatarJob do
      BatchAvatarDownloadJob.perform_now
    end
  end

  test "processes nothing when all actors have avatars" do
    # Fixture actors don't have avatar_urls set
    assert_no_enqueued_jobs only: DownloadAvatarJob do
      BatchAvatarDownloadJob.perform_now
    end
  end
end
