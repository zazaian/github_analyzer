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

    # Create push event in the past (use time travel for created_at)
    repo = Repository.create!(github_id: 9001, name: "test/repo", url: "https://github.com/test/repo")
    push_event = nil
    travel_to 60.days.ago do
      push_event = PushEvent.create!(
        github_event_id: "event_old",
        push_id: 1001,
        actor: old_actor,
        repository: repo,
        raw_payload: {},
        github_created_at: Time.current
      )
    end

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
    # Recent activity - created_at will be now
    PushEvent.create!(
      github_event_id: "event_recent",
      push_id: 1002,
      actor: recent_actor,
      repository: repo,
      raw_payload: {},
      github_created_at: Time.current
    )

    CleanupOldAvatarsJob.perform_now
    recent_actor.reload

    assert recent_actor.avatar.attached?
  end

  test "enforces MAX_AVATARS limit removing oldest attachments" do
    # Clear existing data to have clean test
    ActiveStorage::Attachment.where(record_type: "Actor").delete_all
    Actor.delete_all
    Repository.delete_all
    PushEvent.delete_all

    # Create more actors than MAX_AVATARS with staggered attachment times
    actors = []
    (CleanupOldAvatarsJob::MAX_AVATARS + 10).times do |i|
      actor = Actor.create!(
        github_id: 6000 + i,
        login: "limit_user#{i}",
        avatar_url: "https://avatars.githubusercontent.com/u/#{6000 + i}?v=4"
      )

      # Attach avatars at different times - earlier indices get older attachments
      travel_to (CleanupOldAvatarsJob::MAX_AVATARS + 10 - i).hours.ago do
        actor.avatar.attach(
          io: StringIO.new("fake image #{i}"),
          filename: "avatar.png",
          content_type: "image/png"
        )
      end

      actors << actor
    end

    # Create recent push events so they're not cleaned up for inactivity
    repo = Repository.create!(github_id: 9003, name: "test/repo3", url: "https://github.com/test/repo3")
    actors.each_with_index do |actor, i|
      PushEvent.create!(
        github_event_id: "event_limit_#{i}",
        push_id: 2000 + i,
        actor: actor,
        repository: repo,
        raw_payload: {},
        github_created_at: Time.current
      )
    end

    initial_count = ActiveStorage::Attachment.where(record_type: "Actor", name: "avatar").count
    assert_equal CleanupOldAvatarsJob::MAX_AVATARS + 10, initial_count

    CleanupOldAvatarsJob.perform_now

    final_count = ActiveStorage::Attachment.where(record_type: "Actor", name: "avatar").count
    assert_equal CleanupOldAvatarsJob::MAX_AVATARS, final_count

    # Verify the actors with newest attachments (higher indices) kept their avatars
    actors.last(CleanupOldAvatarsJob::MAX_AVATARS).each do |actor|
      actor.reload
      assert actor.avatar.attached?, "Actor #{actor.login} should have kept avatar"
    end

    # Verify oldest attachments were removed
    actors.first(10).each do |actor|
      actor.reload
      assert_not actor.avatar.attached?, "Actor #{actor.login} should have had avatar removed"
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
