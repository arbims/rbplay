module Musique
  module UI
    # Applique la feuille de style. Les couleurs restent celles du thème du bureau.
    module Styles
      PATH = File.expand_path("../../../assets/player.css", __dir__)

      def self.apply
        return if @applied

        provider = Gtk::CssProvider.new
        provider.load(path: PATH)
        Gtk::StyleContext.add_provider_for_display(
          Gdk::Display.default,
          provider,
          :application
        )
        @applied = true
      end
    end
  end
end
