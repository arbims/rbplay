module Musique
  # Application GTK : une fenêtre de lecteur à chaque activation.
  class Application < Gtk::Application
    def initialize
      super("local.rbplay.Player", :flags_none)
      signal_connect("activate") { open_player }
    end

    # Pose le style, puis affiche la fenêtre principale.
    def open_player
      UI::Styles.apply
      Gtk::Window.set_default_icon_name("local.rbplay.Player") if Gtk::Window.respond_to?(:set_default_icon_name)
      UI::Window.new(self).present
    end
  end
end
