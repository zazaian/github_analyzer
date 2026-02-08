require "test_helper"

class CleanupOldAvatarsJobTest < ActiveJob::TestCase
  test "removes avatars for actors inactive beyond retention period" do
    # Create an actor with old activity
    old_actor = Actor.create!(
      github_id: 5001,
      login: "old_user",
      avatar_url: "https://avatars.githubusercontent.com/u/5001?v=4"
    )

    old_actor.avatar.attach(
      io: StringIO.new("fake image"),
      filename: "avatar.png",
      content_type: "image/png"
    )

    # Create old push event (beyond retention period)
    repo = Repository.create!(github_id: 9001, name: "test/repo", url: "https://github.com/test/repo")
    PushEvent.create!(
      github_id: "event_old",
      actor: old_actor,
      repository: repo,
      payload: {},
      event_created_at: 60.days.ago
    )

    assert old_actor.avatar.attached?

    CleanupOldAvatarsJob.perform_now
    old_actor.reload

    assert_not old_actor.avatar.attached?
  end

  test "keeps avatars for recently active actors" do
    # Create an actor with recent activity
    recent_actor = Actor.create!(
      github_id: 5002,
      login: "recent_user",
      avatar_url: "https://avatars.githubusercontent.com/u/5002?v=4"
    )

    recent_actor.avatar.attach(
      io: StringIO.new("fake image"),
      filename: "avatar.png",
      content_type: "image/png"
    )

    repo = Repository.create!(github_id: 9002, name: "test/repo2", url: "https://github.com/test/repo2")
    PushEvent.create!(
      github_id: "event_recent",
      actor: recent_actor,
      repository: repo,
      payload: {},
      event_created_at: 5.days.ago
    )

    CleanupOldAvatarsJob.perform_now
    recent_actor.reload

    assert recent_actor.avatar.attached?
  end

  test "enforces MAX_AVATARS limit keeping most recently active" do
    # Clear existing data to have clean test
    ActiveStorage::Attachment.where(record_type: "Actor").delete_all
    Actor.delete_all
    Repository.delete_all
    PushEvent.delete_all

    # Create more actors than MAX_AVATARS
    actors = (CleanupOldAvatarsJob::MAX_AVATARS + 10).times.map do |i|
      actor = Actor.create!(
        github_id: 6000 + i,
        login: "limit_user#{i}",
        avatar_url: "https://avatars.githubusercontent.com/u/#{6000 + i}?v=4"
      )

      actor.avatar.attach(
        io: StringIO.new("fake image #{i}"),
        filename: "avatar.png",
        content_type: "image/png"
      )

      actor
    end

    # Create push events with varying recency
    repo = Repository.create!(github_id: 9003, name: "test/repo3", url: "https://github.com/test/repo3")

    actors.each_with_index do |actor, i|
      PushEvent.create!(
        github_id: "event_limit_#{i}",
        actor: actor,
        repository: repo,
        payload: {},
        event_created_at: i.days.ago # More recent actors have lower index
      )
    end

    initial_count = ActiveStorage::Attachment.where(record_type: "Actor", name: "avatar").count
    assert_equal CleanupOldAvatarsJob::MAX_AVATARS + 10, initial_count

    CleanupOldAvatarsJob.perform_now

    final_count = ActiveStorage::Attachment.where(record_type: "Actor", name: "avatar").count
    assert_equal CleanupOldAvatarsJob::MAX_AVATARS, final_count

    # Verify the most recently active actors kept their avatars
    actors.first(CleanupOldAvatarsJob::MAX_AVATARS).each do |actor|
      actor.reload
      assert actor.avatar.attached?, "Actor #{actor.login} should have kept avatar"
    end
  end

  test "handles actors with no push events" do
    # Actor with avatar but no push events should be cleaned up
    no_events_actor = Actor.create!(
      github_id: 7001,
      login: "no_events_user",
      avatar_url: "https://avatars.githubusercontent.com/u/7001?v=4"
    )

    no_events_actor.avatar.attach(
      io: StringIO.new("fake image"),
      filename: "avatar.png",
      content_type: "image/png"
    )

    CleanupOldAvatarsJob.perform_now
    no_events_actor.reload

    # Should be cleaned up as it has no activity
    assert_not no_events_actor.avatar.attached?
  end
end
