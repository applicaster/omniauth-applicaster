require "logger"
require "stringio"

module LogCaptureHelper
  RSpec.configure do |config|
    config.include self
  end

  # What the gem writes to its logger during the example, from the first call on.
  def captured_log
    @captured_log ||= StringIO.new.tap do |io|
      allow(Rails).to receive(:logger).and_return(Logger.new(io))
    end
  end
end
