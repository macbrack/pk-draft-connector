# The webhook client (core/http.rb): a multipart POST and a GET, through Net::HTTP (Rejuvenation) or mkxp-z's
# HTTPLite (Tectonic). A failure is false or nil, never a raise, and HTTPLite is only ever given text.
require_relative 'support/rejuvenation'
require 'net/http'
require 'json'
require 'zlib'

H = DraftHTTP
URL = 'https://discord.com/api/webhooks/1/x'

H.remove_instance_variable(:@client) if H.instance_variable_defined?(:@client)
check("an engine with Ruby's net/http on its load path uses Net::HTTP", H.client == :net_http)
saved = $LOAD_PATH.dup
$LOAD_PATH.replace(['/nowhere'])
H.remove_instance_variable(:@client)
require_path_free = H.client
$LOAD_PATH.replace(saved)
H.remove_instance_variable(:@client)
check("and so does one where it's already loaded, whatever its load path", require_path_free == :net_http)

require 'net/http'
sent = nil
answer = nil
Net::HTTP.class_eval { define_method(:request) { |req, *a| sent = req; answer.call } }
answer = -> { Net::HTTPNoContent.new('1.1', '204', 'No Content') }
ok = H.post_file("#{URL}?wait=false", "Aby", "\x1F\x8Bbin".b, "pc.json.gz", "application/gzip")
check("Net::HTTP posts multipart with payload_json and the file", ok && sent.is_a?(Net::HTTP::Post) &&
      sent.path == "/api/webhooks/1/x?wait=false" && sent["Content-Type"].start_with?("multipart/form-data; boundary=") &&
      sent.body.include?('name="payload_json"') && sent.body.include?('{"content":"Aby"}') &&
      sent.body.include?('filename="pc.json.gz"') && sent.body.include?("\x1F\x8Bbin".b))
answer = lambda do
  res = Net::HTTPOK.new('1.1', '200', 'OK')
  res.instance_variable_set(:@read, true)
  res.instance_variable_set(:@body, '{"content":"draft-roster v1 AA=="}')
  res
end
check("Net::HTTP GETs the message", H.get("#{URL}/messages/5") == '{"content":"draft-roster v1 AA=="}' &&
      sent.is_a?(Net::HTTP::Get) && sent.path == '/api/webhooks/1/x/messages/5')
check("a roster read through it comes back as the message's content",
      DraftRoster.content(H.get("#{URL}/messages/5")) == 'draft-roster v1 AA==')
answer = -> { Net::HTTPNotFound.new('1.1', '404', 'Not Found') }
check("a refused post is false and a deleted message nil",
      H.post_file(URL, "n", "x", "pc.json", "application/json") == false && H.get("#{URL}/messages/5").nil?)
answer = -> { raise SocketError, "offline" }
check("offline is false or nil, not a raise",
      H.post_file(URL, "n", "x", "pc.json", "application/json") == false && H.get("#{URL}/messages/5").nil?)

# mkxp-z's HTTPLite (Tectonic): post_body(url, body, content type) and get(url), each answering a Hash.
module HTTPLite
  class << self
    attr_accessor :calls, :answer
    def post_body(url, body, type) calls << [:post, url, body, type]; answer.call end
    def get(url) calls << [:get, url]; answer.call end
  end
end
HTTPLite.calls = []
H.client = :httplite
HTTPLite.answer = -> { { status: 204, body: '' } }
json = '{"v":1,"party":[]}'
check("HTTPLite gets text only: the payload goes as plain JSON", !H.binary? &&
      DraftTracker.file_for(json) == [json, 'pc.json', 'application/json'])
ok = H.post_file(URL, "Aby", json, "pc.json", "application/json")
call = HTTPLite.calls.last
check("HTTPLite posts the same multipart body", ok && call[0] == :post && call[1] == URL &&
      call[3].start_with?("multipart/form-data; boundary=") && call[2].include?('filename="pc.json"') &&
      call[2].include?(json) && !call[2].include?("\0"))
HTTPLite.answer = -> { { status: 200, body: '{"content":"x"}' } }
check("HTTPLite GETs the message", H.get("#{URL}/messages/5") == '{"content":"x"}' && HTTPLite.calls.last == [:get, "#{URL}/messages/5"])
HTTPLite.answer = -> { { status: 404, body: 'gone' } }
check("HTTPLite: a refusal is false or nil", H.post_file(URL, "n", "x", "pc.json", "application/json") == false &&
      H.get("#{URL}/messages/5").nil?)
MKXPError = Class.new(StandardError) unless defined?(MKXPError)
HTTPLite.answer = -> { raise MKXPError, "Could not establish connection" }
check("HTTPLite: offline is false or nil, not a raise", H.post_file(URL, "n", "x", "pc.json", "application/json") == false &&
      H.get("#{URL}/messages/5").nil?)

H.client = nil
check("an engine with no client sends nothing and reads nothing",
      H.post_file(URL, "n", "x", "pc.json", "application/json") == false && H.get(URL).nil?)
H.client = :net_http
check("with net/http the payload is gzipped", DraftTracker.file_for(json)[1] == 'pc.json.gz' &&
      Zlib.gunzip(DraftTracker.file_for(json)[0]) == json)
