require "logger"

# The gem runs inside Rails apps and logs through Rails.logger. These specs run without
# Rails, so give them a stand-in that discards everything unless an example captures it.
unless defined?(Rails)
  module Rails
    def self.logger
      @logger ||= Logger.new(IO::NULL)
    end
  end
end
