require "test_helper"

class ActorTest < ActiveSupport::TestCase
  test "requires github_id" do
    actor = Actor.new(login: "testuser")
    assert_not actor.valid?
    assert_includes actor.errors[:github_id], "can't be blank"
  end

  test "github_id must be unique" do
    Actor.create!(github_id: 123, login: "user1")
    actor = Actor.new(github_id: 123, login: "user2")
    assert_not actor.valid?
    assert_includes actor.errors[:github_id], "has already been taken"
  end

  test "find_or_create_from_event creates new actor" do
    event_data = {
      "id" => 456,
      "login" => "newuser",
      "avatar_url" => "https://avatars.githubusercontent.com/u/456?",
      "url" => "https://api.github.com/users/newuser"
    }

    assert_difference "Actor.count", 1 do
      actor = Actor.find_or_create_from_event(event_data)
      assert_equal 456, actor.github_id
      assert_equal "newuser", actor.login
      assert_equal "https://api.github.com/users/newuser", actor.url
    end
  end

  test "find_or_create_from_event finds existing actor" do
    existing = Actor.create!(github_id: 789, login: "existinguser")

    event_data = {
      "id" => 789,
      "login" => "existinguser",
      "avatar_url" => "https://example.com/avatar",
      "url" => "https://api.github.com/users/existinguser"
    }

    assert_no_difference "Actor.count" do
      actor = Actor.find_or_create_from_event(event_data)
      assert_equal existing.id, actor.id
    end
  end

  test "enriched? returns true when enriched_at is set" do
    actor = Actor.new(github_id: 1, enriched_at: Time.current)
    assert actor.enriched?
  end

  test "enriched? returns false when enriched_at is nil" do
    actor = Actor.new(github_id: 1, enriched_at: nil)
    assert_not actor.enriched?
  end

  test "needs_enrichment? is opposite of enriched?" do
    actor = Actor.new(github_id: 1)
    assert actor.needs_enrichment?

    actor.enriched_at = Time.current
    assert_not actor.needs_enrichment?
  end
end
