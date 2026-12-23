# Repeats a piece of work until the process is told to stop. It finishes the current step before it stops.
class WorkerLoop
  def initialize(name, pause: 1, retry_on: [], logger: Rails.logger)
    @name = name
    @pause = pause
    @retry_on = [ *DatabaseOutage::ERRORS, *retry_on ]
    @logger = logger
    @stopping = Queue.new
  end

  def stop = @stopping.close

  def stop_on_signals
    # A signal handler cannot use a lock, and closing a queue takes one.
    %w[INT TERM].each { |signal| trap(signal) { Thread.new { stop } } }
    self
  end

  # The block returns how many things it did. With nothing to do, or when something it needs is down, it waits a little.
  def run
    @logger.info("#{@name} started")
    until @stopping.closed?
      done = begin
        yield
      rescue *@retry_on => error
        @logger.warn("#{@name} will try again: #{error.class}")
        0
      end
      @stopping.pop(timeout: @pause) if done.zero?
    end
    @logger.info("#{@name} stopped")
  end
end
