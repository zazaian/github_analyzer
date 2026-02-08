require "test_helper"

class PushEventTest < ActiveSupport::TestCase
  def sample_event_data(overrides = {})
    {
      "id" => "12345",
      "type" => "PushEvent",
      "actor" => {
        "id" => 100,
        "login" => "testuser",
        "avatar_url" => "https://avatars.githubusercontent.com/u/100?",
        "url" => "https://api.github.com/users/testuser"
      },
      "repo" => {
        "id" => 200,
        "name" => "testuser/testrepo",
        "url" => "https://api.github.com/repos/testuser/testrepo"
      },
      "payload" => {
        "push_id" => 99999,
        "ref" => "refs/heads/main",
        "head" => "abc123",
        "before" => "def456"
      },
      "created_at" => "2024-01-15T10:30:00Z"
    }.deep_merge(overrides)
  end

  test "requires github_event_id" do
    actor = Actor.create!(github_id: 1, login: "user")
    repo = Repository.create!(github_id: 1, name: "user/repo")

    event = PushEvent.new(push_id: 123, actor: actor, repository: repo)
    assert_not event.valid?
    assert_includes event.errors[:github_event_id], "can't be blank"
  end

  test "requires push_id" do
    actor = Actor.create!(github_id: 1, login: "user")
    repo = Repository.create!(github_id: 1, name: "user/repo")

    event = PushEvent.new(github_event_id: "123", actor: actor, repository: repo)
    assert_not event.valid?
    assert_includes event.errors[:push_id], "can't be blank"
  end

  test "github_event_id must be unique" do
    actor = Actor.create!(github_id: 1, login: "user")
    repo = Repository.create!(github_id: 1, name: "user/repo")

    PushEvent.create!(github_event_id: "123", push_id: 1, actor: actor, repository: repo)
    event = PushEvent.new(github_event_id: "123", push_id: 2, actor: actor, repository: repo)

    assert_not event.valid?
    assert_includes event.errors[:github_event_id], "has already been taken"
  end

  test "create_from_event creates push event with associated records" do
    event_data = sample_event_data

    assert_difference [ "PushEvent.count", "Actor.count", "Repository.count" ], 1 do
      push_event = PushEvent.create_from_event(event_data)

      assert push_event.persisted?
      assert_equal "12345", push_event.github_event_id
      assert_equal 99999, push_event.push_id
      assert_equal "refs/heads/main", push_event.ref
      assert_equal "abc123", push_event.head
      assert_equal "def456", push_event.before
      assert_equal "testuser", push_event.actor.login
      assert_equal "testuser/testrepo", push_event.repository.name
    end
  end

  test "create_from_event stores raw payload" do
    event_data = sample_event_data
    push_event = PushEvent.create_from_event(event_data)

    assert_equal event_data, push_event.raw_payload
  end

  test "create_from_event is idempotent - returns nil for duplicate" do
    event_data = sample_event_data

    first = PushEvent.create_from_event(event_data)
    assert first.persisted?

    assert_no_difference "PushEvent.count" do
      second = PushEvent.create_from_event(event_data)
      assert_nil second
    end
  end

  test "create_from_event reuses existing actor" do
    Actor.create!(github_id: 100, login: "existinguser")
    event_data = sample_event_data

    assert_no_difference "Actor.count" do
      assert_difference "PushEvent.count", 1 do
        PushEvent.create_from_event(event_data)
      end
    end
  end

  test "create_from_event reuses existing repository" do
    Repository.create!(github_id: 200, name: "existing/repo")
    event_data = sample_event_data

    assert_no_difference "Repository.count" do
      assert_difference "PushEvent.count", 1 do
        PushEvent.create_from_event(event_data)
      end
    end
  end

  test "already_ingested? returns true for existing event" do
    event_data = sample_event_data
    PushEvent.create_from_event(event_data)

    assert PushEvent.already_ingested?("12345")
  end

  test "already_ingested? returns false for new event" do
    assert_not PushEvent.already_ingested?("nonexistent")
  end
end
