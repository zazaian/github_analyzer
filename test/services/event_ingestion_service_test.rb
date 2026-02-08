require "test_helper"

class EventIngestionServiceTest < ActiveSupport::TestCase
  def sample_push_event(id: "12345", actor_id: 100, repo_id: 200)
    {
      "id" => id,
      "type" => "PushEvent",
      "actor" => {
        "id" => actor_id,
        "login" => "user#{actor_id}",
        "avatar_url" => "https://avatars.githubusercontent.com/u/#{actor_id}?",
        "url" => "https://api.github.com/users/user#{actor_id}"
      },
      "repo" => {
        "id" => repo_id,
        "name" => "user/repo#{repo_id}",
        "url" => "https://api.github.com/repos/user/repo#{repo_id}"
      },
      "payload" => {
        "push_id" => id.to_i,
        "ref" => "refs/heads/main",
        "head" => "abc123",
        "before" => "def456"
      },
      "created_at" => "2024-01-15T10:30:00Z"
    }
  end

  def sample_create_event
    {
      "id" => "99999",
      "type" => "CreateEvent",
      "actor" => { "id" => 1, "login" => "user" },
      "repo" => { "id" => 1, "name" => "user/repo" },
      "payload" => { "ref_type" => "branch" }
    }
  end

  class MockClient
    attr_accessor :events, :not_modified, :rate_limited, :error
    attr_reader :poll_interval

    def initialize
      @events = []
      @not_modified = false
      @rate_limited = false
      @error = nil
      @poll_interval = 60
    end

    def fetch_events
      return { events: [], not_modified: true } if @not_modified
      return { events: [], not_modified: false, rate_limited: true } if @rate_limited
      return { events: [], not_modified: false, error: @error } if @error

      { events: @events, not_modified: false }
    end

    def rate_limited?
      @rate_limited
    end

    def seconds_until_reset
      60
    end
  end

  test "ingest_once processes push events" do
    client = MockClient.new
    client.events = [ sample_push_event(id: "1"), sample_push_event(id: "2", actor_id: 101) ]

    service = EventIngestionService.new(client: client)

    assert_difference "PushEvent.count", 2 do
      stats = service.ingest_once
      assert_equal 2, stats[:processed]
      assert_equal 0, stats[:skipped]
      assert_equal 0, stats[:errors]
    end
  end

  test "ingest_once filters non-push events" do
    client = MockClient.new
    client.events = [ sample_push_event, sample_create_event ]

    service = EventIngestionService.new(client: client)

    assert_difference "PushEvent.count", 1 do
      stats = service.ingest_once
      assert_equal 1, stats[:processed]
    end
  end

  test "ingest_once skips already ingested events" do
    # Pre-create the event
    PushEvent.create_from_event(sample_push_event(id: "existing"))

    client = MockClient.new
    client.events = [ sample_push_event(id: "existing"), sample_push_event(id: "new", actor_id: 999, repo_id: 999) ]

    service = EventIngestionService.new(client: client)

    assert_difference "PushEvent.count", 1 do
      stats = service.ingest_once
      assert_equal 1, stats[:processed]
      assert_equal 1, stats[:skipped]
    end
  end

  test "ingest_once handles not modified response" do
    client = MockClient.new
    client.not_modified = true

    service = EventIngestionService.new(client: client)

    assert_no_difference "PushEvent.count" do
      stats = service.ingest_once
      assert_equal 0, stats[:processed]
    end
  end

  test "ingest_once handles rate limited response" do
    client = MockClient.new
    client.rate_limited = true

    service = EventIngestionService.new(client: client)

    assert_no_difference "PushEvent.count" do
      stats = service.ingest_once
      assert_equal 0, stats[:processed]
    end
  end

  test "ingest_once handles error response" do
    client = MockClient.new
    client.error = "Connection failed"

    service = EventIngestionService.new(client: client)

    assert_no_difference "PushEvent.count" do
      stats = service.ingest_once
      assert_equal 0, stats[:processed]
    end
  end

  test "stats accumulate across multiple events" do
    client = MockClient.new
    client.events = [
      sample_push_event(id: "1"),
      sample_push_event(id: "2", actor_id: 101),
      sample_push_event(id: "3", actor_id: 102, repo_id: 201)
    ]

    service = EventIngestionService.new(client: client)
    stats = service.ingest_once

    assert_equal 3, stats[:processed]
    assert_equal 0, stats[:skipped]
    assert_equal 0, stats[:errors]
  end
end
