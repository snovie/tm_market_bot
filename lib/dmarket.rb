require 'json'
require 'ed25519'
require 'byebug'
require 'httparty'
require 'open-uri'

module Bot
  class Dmarket

    def initialize(public_key, private_key)
      @public_key = public_key
      @private_key = private_key
    end

    def start
      get_user_info
    end

    private

    def public_key
      @public_key
    end

    def private_key
      @private_key
    end

    def root_api_url
      'https://api.dmarket.com'
    end

    def api_url_path
      @api_url_path
    end

    def req_method
      @req_method
    end

    def body
      @body
    end

    def encoded_string_to_sign
      # Concat string that will be sign. @body should be empty string for 'GET'
      # or json params for 'POST'
      string_to_sign = req_method + api_url_path + body + timestamp
      string_to_sign.encode('utf-8')
    end

    def timestamp
      Time.now.to_i.to_s
    end

    def signing_key
      to_64 = private_key.scan(/../).map { |x| x.hex.chr }.join
      to_32 = to_64.scan(/../).map { |x| x.hex.chr }.join
      # Get signing key signed by private key from dmarket.
      Ed25519::SigningKey.new(to_32)
    end

    def signature
      # Get signature for 'X-Request-Sign' header encoded to hex with
      # given prefix
      signature = signing_key.sign(encoded_string_to_sign)
      signature_to_hex = signature.each_byte.map { |b| b.to_s(16) }.join
      "dmar ed25519 " + signature_to_hex
    end

    def headers
      # Get headers for request, this always has same keys.
      { "X-Api-Key": public_key,
        "X-Request-Sign": signature,
        "X-Sign-Date": timestamp,
        "Content-Type": "application/json",
        "charset": "utf-8 " }
    end

    def market_list_info_avg
      url = "https://market.csgo.com/api/v2/get-list-items-info?key="\
            "ATT3D35e2E098HCKMTvRX7p1mD1cUFz&list_hash_name[]=#{URI.encode(@title)}"
      to_dollar(get(url)['data'][@title]['average'])
    end

    def to_dollar(rub)
      rub / currency * 100
    end

    def currency
      74
    end

    def dm_offers_by_title(avg)
      @api_url_path = "/exchange/v1/offers-by-title?Title=#{URI.encode(@title)}&Limit=100"
      @body = ''
      @req_method = 'GET'

      objects = get(dm_url, headers)['objects']
      return [] unless objects.any?

      buyable_objects = objects.select do |el|
        avg && avg > (el['price']['USD'].to_f * buy_percent)
      end

      buyable_objects.map do |el|
        { offerId: el['extra']['offerId'], price: el['price']['USD'] }
      end
    end

    def buy_percent
      1.4
    end

    def get_user_info
      @req_method = 'GET'
      @api_url_path = "/account/v1/user"
      @body = ''

      p get(dm_url, headers)
    end

    def get(url, headers = nil)
      HTTParty.get(url, headers: headers)
    end

    def post(url, body, headers)
      HTTParty.post(url, body: body, headers: headers)
    end

    def patch(url, body, headers)
      HTTParty.patch(url, body: body, headers: headers)
    end

    def dm_buy(offers)
      return unless offers.any?

      @api_url_path = "/exchange/v1/offers-buy"
      offers[0..5].map do |offer|
        @body = body_offers(offer[:offerId], offer[:price])
        @req_method = 'PATCH'

        patch(dm_url, body, headers)['status']
      end
    end

    def body_offers(offerId, price)
      { "offers": [
        {
          "offerId": "#{offerId}",
          "price": {
            "amount": "#{price}",
            "currency": "USD"
          },
          "type": "dmarket"
        }
      ]}.to_json
    end

    def dm_url
      root_api_url + api_url_path
    end

    def market_items
      url = "https://market.csgo.com/api/v2/prices/USD.json"
      # 'market_hash_name', 'price' keys
      get(url)['items'].select do |item|
        !item['market_hash_name'][/(?:Case|Sticker|Souvenir|Death\sSentence|Capsule)/] &&
          item['price'].to_f < 5
      end
    end

    def processing_buy_items
      market_items.map do |item|
        @title = item['market_hash_name']
        avg = market_list_info_avg
        dm_buy(dm_offers_by_title(avg))
      end
    end
  end
end
