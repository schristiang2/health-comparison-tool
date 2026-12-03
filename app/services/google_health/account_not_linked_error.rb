module GoogleHealth
  # The Google account has no Google Health profile linked to it yet. The API
  # answers every data call with 400 FAILED_PRECONDITION / ACCOUNT_NOT_LINKED
  # until the user links their Fitbit account in the Google Health app.
  # https://developers.google.com/health/migration
  # https://developers.google.com/health/setup#link-google-health
  class AccountNotLinkedError < Error
    DEFAULT_LINK_URL = "https://fitbit.google.com/auth/signup".freeze

    attr_reader :link_url

    def initialize(link_url: nil)
      @link_url = link_url.presence || DEFAULT_LINK_URL
      super(
        "Your Google account isn't linked to Google Health yet. Open the Google Health app, " \
        "sign in with the same Google account and link your Fitbit account (or go to #{@link_url}), " \
        "then connect again."
      )
    end
  end
end
