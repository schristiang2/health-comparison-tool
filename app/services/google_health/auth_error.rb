module GoogleHealth
  # The stored tokens no longer work (revoked, expired refresh token, or a
  # repeated 401). The only fix is for the user to connect again, so the
  # connection is marked needs_reauth.
  class AuthError < Error; end
end
