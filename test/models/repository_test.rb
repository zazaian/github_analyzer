require "test_helper"

class RepositoryTest < ActiveSupport::TestCase
  test "requires github_id" do
    repo = Repository.new(name: "test/repo")
    assert_not repo.valid?
    assert_includes repo.errors[:github_id], "can't be blank"
  end

  test "github_id must be unique" do
    Repository.create!(github_id: 123, name: "user/repo1")
    repo = Repository.new(github_id: 123, name: "user/repo2")
    assert_not repo.valid?
    assert_includes repo.errors[:github_id], "has already been taken"
  end

  test "find_or_create_from_event creates new repository" do
    event_data = {
      "id" => 456,
      "name" => "octocat/hello-world",
      "url" => "https://api.github.com/repos/octocat/hello-world"
    }

    assert_difference "Repository.count", 1 do
      repo = Repository.find_or_create_from_event(event_data)
      assert_equal 456, repo.github_id
      assert_equal "octocat/hello-world", repo.name
      assert_equal "https://api.github.com/repos/octocat/hello-world", repo.url
    end
  end

  test "find_or_create_from_event finds existing repository" do
    existing = Repository.create!(github_id: 789, name: "existing/repo")

    event_data = {
      "id" => 789,
      "name" => "existing/repo",
      "url" => "https://api.github.com/repos/existing/repo"
    }

    assert_no_difference "Repository.count" do
      repo = Repository.find_or_create_from_event(event_data)
      assert_equal existing.id, repo.id
    end
  end

  test "enriched? returns true when enriched_at is set" do
    repo = Repository.new(github_id: 1, enriched_at: Time.current)
    assert repo.enriched?
  end

  test "needs_enrichment? returns true when not enriched" do
    repo = Repository.new(github_id: 1)
    assert repo.needs_enrichment?
  end
end
