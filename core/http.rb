# The connector's only way out: a POST to the draft bot's own address (`post`, direct sync), and for a link file made
# before the bot had one, a multipart POST to the bot's Discord webhook and a GET of a webhook message.
#
# Two engines, two clients. Rejuvenation ships Ruby's standard library next to the .exe, so it uses Net::HTTP with
# the game's cacert.pem. Tectonic's mkxp-z has no standard library but has HTTPLite built in (with its own TLS). The
# client is picked once per session: Net::HTTP when it's loaded or on the load path, a check that never raises
# (MacLeod keeps $DEBUG on, where every exception is costly).
#
# Every call runs on a background thread, never on the game's: callers start the thread. Neither call raises: a
# failure (offline, Discord down, a refused request) is false or nil, and the caller tries again later. Caught
# whole, because with $DEBUG on an exception that escapes a thread stops the game.
module DraftHTTP
  CA_FILE = 'cacert.pem'     # Rejuvenation ships it next to the .exe
  TIMEOUT = 10               # seconds for the connection and the answer (Net::HTTP; HTTPLite has its own)

  class << self
    attr_writer :client

    # :net_http, :httplite, or nil when the engine has neither (then nothing is ever sent).
    def client
      return @client if defined?(@client)
      @client = if defined?(Net::HTTP) || $LOAD_PATH.any? { |dir| File.file?(File.join(dir.to_s, 'net', 'http.rb')) }
                  :net_http
                elsif defined?(HTTPLite)
                  :httplite
                end
    end

    # Whether a file sent through this client may be binary. HTTPLite's binary handling isn't documented, so it
    # only ever sends text.
    def binary?
      client == :net_http
    end

    # Posts `note` as the message and `body` as one attached file. True when Discord took it.
    def post_file(url, note, body, name, type)
      boundary = "draftconnector#{rand(1 << 32)}"
      data = +''
      data << "--#{boundary}\r\nContent-Disposition: form-data; name=\"payload_json\"\r\n" \
              "Content-Type: application/json\r\n\r\n{\"content\":#{json_str(note)}}\r\n"
      data << "--#{boundary}\r\nContent-Disposition: form-data; name=\"files[0]\"; filename=\"#{name}\"\r\n" \
              "Content-Type: #{type}\r\n\r\n"
      data = data.b << body.b << "\r\n--#{boundary}--\r\n".b
      content_type = "multipart/form-data; boundary=#{boundary}"
      case client
      when :net_http
        require 'net/http'
        req = Net::HTTP::Post.new(URI(url).request_uri, 'Content-Type' => content_type)
        req.body = data
        net_http(url).request(req).is_a?(Net::HTTPSuccess)
      when :httplite
        success?(HTTPLite.post_body(url, data, content_type))
      else
        false
      end
    rescue StandardError, ScriptError
      false
    end

    # Posts `body` (of content type `type`) and gives the answer's body, nil unless it succeeded: the bot's own
    # address answers a sync or a roster read with the roster, and a package request with the package.
    def post(url, body, type)
      case client
      when :net_http
        require 'net/http'
        req = Net::HTTP::Post.new(URI(url).request_uri, 'Content-Type' => type)
        req.body = body.b
        res = net_http(url).request(req)
        res.is_a?(Net::HTTPSuccess) ? res.body.to_s : nil
      when :httplite
        res = HTTPLite.post_body(url, body, type)
        success?(res) ? res[:body].to_s : nil
      end
    rescue StandardError, ScriptError
      nil
    end

    # The body of a GET, nil unless it succeeded.
    def get(url)
      case client
      when :net_http
        require 'net/http'
        res = net_http(url).request(Net::HTTP::Get.new(URI(url).request_uri))
        res.is_a?(Net::HTTPSuccess) ? res.body.to_s : nil
      when :httplite
        res = HTTPLite.get(url)
        success?(res) ? res[:body].to_s : nil
      end
    rescue StandardError, ScriptError
      nil
    end

    def json_str(s)
      '"' + s.to_s.gsub(/[\\"]/) { |c| "\\#{c}" }.gsub(/[\u0000-\u001f]/) { |c| format('\\u%04x', c.ord) } + '"'
    end

    private

    def net_http(url)
      uri = URI(url)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.ca_file = CA_FILE if File.exist?(CA_FILE)
      http.open_timeout = http.read_timeout = TIMEOUT
      http
    end

    # HTTPLite answers {status: Integer, body: String, ...}.
    def success?(res)
      res.is_a?(Hash) && (200..299).cover?(res[:status].to_i)
    end
  end
end
