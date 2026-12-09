# Live tests talk to the real services from docker-compose.yml. They are
# skipped unless LIVE_TESTS=1, so the default test run needs no network.
#
#   docker compose up -d
#   LIVE_TESTS=1 bin/rails test test/live
module LiveTestHelper
  def self.included(base)
    base.setup do
      skip "set LIVE_TESTS=1 (and run docker compose up -d) to run live tests" unless ENV["LIVE_TESTS"] == "1"
      WebMock.allow_net_connect!
    end
    base.teardown { WebMock.disable_net_connect! }
  end

  # A unique prefix so repeated runs never collide on ids.
  def unique_id(name)
    "live/#{SecureRandom.hex(6)}/#{name}"
  end
end
