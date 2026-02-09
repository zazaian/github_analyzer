require "test_helper"
require "webmock/minitest"

class DownloadAvatarJobTest < ActiveJob::TestCase
  setup do
    @actor = Actor.create!(
      github_id: 583231,
      login: "octocat",
      avatar_url: "https://avatars.githubusercontent.com/u/583231?v=4"
    )
  end

  test "downloads and attaches avatar to actor" do
    stub_avatar_request

    assert_not @actor.avatar.attached?

    DownloadAvatarJob.perform_now(@actor.id)
    @actor.reload

    assert @actor.avatar.attached?
    assert_equal "octocat_avatar.png", @actor.avatar.filename.to_s
  end

  test "skips actor without avatar_url" do
    @actor.update!(avatar_url: nil)

    DownloadAvatarJob.perform_now(@actor.id)
    @actor.reload

    assert_not @actor.avatar.attached?
  end

  test "skips actor that already has avatar" do
    @actor.avatar.attach(
      io: StringIO.new("fake image"),
      filename: "existing.png",
      content_type: "image/png"
    )

    # Should not make any HTTP requests
    DownloadAvatarJob.perform_now(@actor.id)

    assert_equal "existing.png", @actor.avatar.filename.to_s
  end

  test "handles non-existent actor gracefully" do
    assert_nothing_raised do
      DownloadAvatarJob.perform_now(999999)
    end
  end

  test "follows redirects" do
    stub_request(:get, @actor.avatar_url)
      .to_return(status: 302, headers: { "Location" => "https://cdn.example.com/avatar.png" })

    stub_request(:get, "https://cdn.example.com/avatar.png")
      .to_return(
        status: 200,
        body: png_image_data,
        headers: { "Content-Type" => "image/png" }
      )

    DownloadAvatarJob.perform_now(@actor.id)
    @actor.reload

    assert @actor.avatar.attached?
  end

  test "retries on timeout errors" do
    stub_request(:get, @actor.avatar_url)
      .to_raise(Net::ReadTimeout)

    assert_enqueued_with(job: DownloadAvatarJob, args: [ @actor.id ]) do
      DownloadAvatarJob.perform_now(@actor.id)
    end
  end

  test "marks actor as failed on 404" do
    stub_request(:get, @actor.avatar_url)
      .to_return(status: 404)

    assert_no_enqueued_jobs do
      DownloadAvatarJob.perform_now(@actor.id)
    end

    @actor.reload
    assert @actor.avatar_failed_at.present?
  end

  test "skips actor with recent failure" do
    @actor.update!(avatar_failed_at: 1.hour.ago)

    # Should not make any HTTP requests
    DownloadAvatarJob.perform_now(@actor.id)
    @actor.reload

    assert_not @actor.avatar.attached?
  end

  test "retries actor after cooldown period" do
    @actor.update!(avatar_failed_at: 2.days.ago)
    stub_avatar_request

    DownloadAvatarJob.perform_now(@actor.id)
    @actor.reload

    assert @actor.avatar.attached?
    assert_nil @actor.avatar_failed_at
  end

  private

  def stub_avatar_request
    stub_request(:get, @actor.avatar_url)
      .to_return(
        status: 200,
        body: png_image_data,
        headers: { "Content-Type" => "image/png" }
      )
  end

  def png_image_data
    # Minimal valid PNG (1x1 transparent pixel)
    "\x89PNG\r\n\x1A\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x06\x00\x00\x00\x1F\x15\xC4\x89\x00\x00\x00\nIDATx\x9Cc\x00\x01\x00\x00\x05\x00\x01\r\n-\xB4\x00\x00\x00\x00IEND\xAEB`\x82".b
  end
end
