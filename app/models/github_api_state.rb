class GithubApiState < ApplicationRecord
  validates :key, presence: true, uniqueness: true

  # Get the singleton state record for events API
  def self.events_state
    find_or_create_by(key: "events") do |state|
      state.last_etag = nil
      state.rate_limit_remaining = nil
      state.rate_limit_reset = nil
      state.poll_interval = 60
    end
  end

  def rate_limited?
    return false if rate_limit_remaining.nil?

    rate_limit_remaining <= 0
  end

  def seconds_until_reset
    return 0 if rate_limit_reset.nil?

    [ rate_limit_reset - Time.now.to_i, 0 ].max
  end
end
